#include "Support.hpp"

#include <qpdf/Buffer.hh>

using namespace omni;

namespace {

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
        nameKeyLength(*other);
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

QpdfResult cqpdf_unprotected(const char *source, const char *password, QpdfReceiver receiver, void *context) {
    return attempt([&] {
        auto pdf = open(source, password);
        QPDFWriter writer(*pdf);
        writer.setOutputMemory();
        writer.setStreamDataMode(qpdf_s_preserve);
        writer.setPreserveEncryption(false);
        writer.write();
        const auto copy = writer.getBufferSharedPointer();
        if (!receiver(context, reinterpret_cast<const char *>(copy->getBuffer()), copy->getSize())) throw Stopped();
    });
}
