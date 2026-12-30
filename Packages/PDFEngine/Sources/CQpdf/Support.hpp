// What all functions of the wrapper share.

#ifndef SUPPORT_HPP
#define SUPPORT_HPP

#include "CQpdf.h"

#include <qpdf/QPDF.hh>
#include <qpdf/QPDFExc.hh>
#include <qpdf/QPDFFormFieldObjectHelper.hh>
#include <qpdf/QPDFObjectHandle.hh>
#include <qpdf/QPDFPageObjectHelper.hh>
#include <qpdf/QPDFSystemError.hh>
#include <qpdf/QPDFWriter.hh>

#include <cerrno>
#include <exception>
#include <memory>
#include <new>
#include <string>
#include <vector>

namespace omni {

using Object = QPDFObjectHandle;

/// Thrown out of the writer when the user has cancelled.
struct Stopped {};

struct WriteFailure {
    int number;
};

class Reporter : public QPDFWriter::ProgressReporter {
public:
    Reporter(QpdfProgress progress, void *context) : progress(progress), context(context) {}

    void reportProgress(int percent) override {
        if (!progress(context, percent)) throw Stopped();
    }

private:
    QpdfProgress progress;
    void *context;
};

/// Old files keep their passwords in one of the old encodings. The first try is the password as it was typed.
std::unique_ptr<QPDF> open(const char *path, const char *password);

/// Newer files need not name the length of the key. The writer wants to know it before it copies a protection.
void nameKeyLength(QPDF &pdf);

/// The text of a file is not always what it says. What is written here is always correct UTF-8.
std::string cleaned(const std::string &text);

/// An entry of a dictionary, or null when there is none. The functions of qpdf for this throw in some cases.
Object lookup(const Object &dictionary, const char *key);

/// What an array contains. Nothing when it is no array.
std::vector<Object> items(const Object &array);

/// The contents of a stream, or as much of them as can be read.
/// - Returns: whether that is everything.
bool unpack(Object stream, std::string &text);

/// A name without its slash, in plain letters. Everything else is written as a number, such as "#20" for a space.
std::string plain(const Object &name);

/// What readers show of a page, before it is turned.
Object::Rectangle visibleArea(QPDFPageObjectHelper page);

/// How far a page is turned clockwise: 0, 90, 180 or 270 degrees.
int turn(QPDFPageObjectHelper page);

/// The field that a place in a form belongs to. Some files repeat its entries at every place.
QPDFFormFieldObjectHelper owner(QPDFFormFieldObjectHelper field);

/// The fields with a signature. Every change makes it worthless.
std::vector<QPDFFormFieldObjectHelper> signatures(QPDF &pdf);

template <typename Setup>
void write(QPDF &pdf, const char *target, QpdfProgress progress, void *context, Setup setup) {
    try {
        QPDFWriter writer(pdf, target);
        // Pictures and texts stay as they are packed. Only their protection changes.
        writer.setStreamDataMode(qpdf_s_preserve);
        setup(writer);
        writer.registerProgressReporter(std::make_shared<Reporter>(progress, context));
        writer.write();
    } catch (const QPDFSystemError &error) {
        throw WriteFailure{error.getErrno()};
    }
}

QpdfResult result(const QPDFExc &error);

/// No C++ exception may reach Swift.
template <typename Work> QpdfResult attempt(Work work) {
    try {
        work();
        return QpdfResultSuccess;
    } catch (const Stopped &) {
        return QpdfResultStopped;
    } catch (const QPDFExc &error) {
        return result(error);
    } catch (const QPDFSystemError &) {
        return QpdfResultCannotRead;
    } catch (const WriteFailure &failure) {
        return failure.number == ENOSPC ? QpdfResultNoSpace : QpdfResultCannotWrite;
    } catch (const std::bad_alloc &) {
        return QpdfResultTooMuchMemory;
    } catch (...) {
        return QpdfResultDamaged;
    }
}

} // namespace omni

#endif
