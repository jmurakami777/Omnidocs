#include "CQpdf.h"

#include <qpdf/QPDF.hh>
#include <qpdf/QPDFExc.hh>
#include <qpdf/QPDFObjectHandle.hh>
#include <qpdf/QPDFSystemError.hh>
#include <qpdf/QPDFWriter.hh>
#include <qpdf/QUtil.hh>

#include <cerrno>
#include <exception>
#include <memory>
#include <new>
#include <string>

namespace {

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

std::unique_ptr<QPDF> openOnce(const char *path, const std::string &password) {
    auto pdf = std::make_unique<QPDF>();
    pdf->setSuppressWarnings(true);
    pdf->processFile(path, password.c_str());
    return pdf;
}

/// Old files keep their passwords in one of the old encodings. The first try is the password as it was typed.
std::unique_ptr<QPDF> open(const char *path, const char *password) {
    const auto passwords = QUtil::possible_repaired_encodings(password);
    for (size_t index = 0; index + 1 < passwords.size(); ++index) {
        try {
            return openOnce(path, passwords[index]);
        } catch (const QPDFExc &error) {
            if (error.getErrorCode() != qpdf_e_password) throw;
        }
    }
    return openOnce(path, passwords.back());
}

QpdfCipher cipher(QPDF &pdf, uint32_t &permissions) {
    int revision = 0, rights = 0, version = 0;
    QPDF::encryption_method_e streams, strings, files;
    if (!pdf.isEncrypted(revision, rights, version, streams, strings, files)) return QpdfCipherNone;
    permissions = static_cast<uint32_t>(rights);
    // The first versions of the format knew nothing else, so they do not say it.
    if (version < 4) return QpdfCipherRC4;
    if (streams != strings || streams != files) return QpdfCipherOther;
    switch (streams) {
    case QPDF::e_rc4: return QpdfCipherRC4;
    case QPDF::e_aes: return QpdfCipherAES128;
    case QPDF::e_aesv3: return QpdfCipherAES256;
    default: return QpdfCipherOther;
    }
}

template <typename Setup>
void write(QPDF &pdf, const char *target, QpdfProgress progress, void *context, Setup setup) {
    try {
        QPDFWriter writer(pdf, target);
        setup(writer);
        // Pictures and texts stay as they are packed. Only their protection changes.
        writer.setStreamDataMode(qpdf_s_preserve);
        writer.registerProgressReporter(std::make_shared<Reporter>(progress, context));
        writer.write();
    } catch (const QPDFSystemError &error) {
        throw WriteFailure{error.getErrno()};
    }
}

QpdfResult result(const QPDFExc &error) {
    switch (error.getErrorCode()) {
    case qpdf_e_password: return QpdfResultWrongPassword;
    case qpdf_e_unsupported: return QpdfResultUnsupported;
    case qpdf_e_system: return QpdfResultCannotRead;
    default: return QpdfResultDamaged;
    }
}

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

} // namespace

QpdfResult cqpdf_read(const char *path, const char *password, QpdfProtection *protection) {
    return attempt([&] {
        auto pdf = open(path, password);
        uint32_t permissions = UINT32_MAX;
        const auto method = cipher(*pdf, permissions);
        *protection = {method, permissions, method == QpdfCipherNone || pdf->ownerPasswordMatched()};
    });
}

QpdfResult cqpdf_protect(
    const char *source, const char *password, const char *target, const char *userPassword, const char *ownerPassword,
    uint32_t permissions, QpdfProgress progress, void *context
) {
    return attempt([&] {
        // The places are those of the PDF standard, which counts from 1.
        const auto allows = [permissions](int place) { return (permissions & (1u << (place - 1))) != 0; };
        write(*open(source, password), target, progress, context, [&](QPDFWriter &writer) {
            writer.setR6EncryptionParameters(
                userPassword, ownerPassword,
                /* reading aloud */ true, /* copying */ allows(5), /* moving pages */ allows(11),
                /* comments */ allows(6), /* filling in forms */ allows(9), /* everything else */ allows(4),
                allows(3) ? (allows(12) ? qpdf_r3p_full : qpdf_r3p_low) : qpdf_r3p_none,
                /* title and author are protected, too */ true
            );
        });
    });
}

QpdfResult cqpdf_protect_like(
    const char *source, const char *model, const char *password, const char *target, QpdfProgress progress,
    void *context
) {
    return attempt([&] {
        auto other = open(model, password);
        // Newer files need not name the length of the key. The writer wants to know it.
        auto entries = other->getTrailer().getKey("/Encrypt");
        if (entries.isDictionary()) {
            const auto length = static_cast<long long>(other->getEncryptionKey().size()) * 8;
            entries.replaceKey("/Length", QPDFObjectHandle::newInteger(length));
        }
        write(*open(source, password), target, progress, context, [&](QPDFWriter &writer) {
            writer.copyEncryptionParameters(*other);
        });
    });
}

QpdfResult cqpdf_unprotect(
    const char *source, const char *password, const char *target, QpdfProgress progress, void *context
) {
    return attempt([&] {
        write(*open(source, password), target, progress, context, [](QPDFWriter &writer) {
            writer.setPreserveEncryption(false);
        });
    });
}
