// What all functions of the wrapper share.

#ifndef SUPPORT_HPP
#define SUPPORT_HPP

#include "CQpdf.h"

#include <qpdf/QPDF.hh>
#include <qpdf/QPDFExc.hh>
#include <qpdf/QPDFObjectHandle.hh>
#include <qpdf/QPDFSystemError.hh>
#include <qpdf/QPDFWriter.hh>

#include <cerrno>
#include <exception>
#include <memory>
#include <new>
#include <string>

namespace omni {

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
