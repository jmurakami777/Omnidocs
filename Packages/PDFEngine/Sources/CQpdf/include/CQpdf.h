// Passwords of PDF files for Swift. The work is done by qpdf in the folder `qpdf`.

#ifndef CQPDF_H
#define CQPDF_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum __attribute__((enum_extensibility(closed))) QpdfResult : int32_t {
    QpdfResultSuccess,
    QpdfResultDamaged,
    QpdfResultWrongPassword,
    /// For example a file that is protected with a certificate.
    QpdfResultUnsupported,
    QpdfResultCannotRead,
    QpdfResultCannotWrite,
    QpdfResultNoSpace,
    QpdfResultTooMuchMemory,
    /// The receiver of the progress wanted it.
    QpdfResultStopped
} QpdfResult;

typedef enum __attribute__((enum_extensibility(closed))) QpdfCipher : int32_t {
    QpdfCipherNone,
    QpdfCipherRC4,
    QpdfCipherAES128,
    QpdfCipherAES256,
    /// Unknown, or not the same for texts, pictures and attachments.
    QpdfCipherOther
} QpdfCipher;

typedef struct {
    QpdfCipher cipher;
    /// What the user password allows. The bits are those of the entry P in the file.
    uint32_t permissions;
    /// Whether the password is the one that allows everything.
    bool isOwner;
} QpdfProtection;

/// Takes the progress from 0 to 100. Returns false to stop.
typedef bool (*QpdfProgress)(void *context, int32_t percent);

/// All texts are UTF-8. An empty password means none. When writing fails, a part of the target can be left.
QpdfResult cqpdf_read(const char *path, const char *password, QpdfProtection *protection);

/// Writes a copy that is protected with AES-256.
QpdfResult cqpdf_protect(
    const char *source, const char *password, const char *target, const char *userPassword, const char *ownerPassword,
    uint32_t permissions, QpdfProgress progress, void *context
);

/// Writes a copy with the passwords and rights of another file. That works without knowing its owner password.
/// The password must open both files, as far as they are protected.
QpdfResult cqpdf_protect_like(
    const char *source, const char *model, const char *password, const char *target, QpdfProgress progress,
    void *context
);

/// Writes a copy without protection.
QpdfResult cqpdf_unprotect(
    const char *source, const char *password, const char *target, QpdfProgress progress, void *context
);

#ifdef __cplusplus
}
#endif

#endif
