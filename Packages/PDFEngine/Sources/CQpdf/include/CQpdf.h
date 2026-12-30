// Reads and changes PDF files for Swift. The work is done by qpdf in the folder `qpdf`.

#ifndef CQPDF_H
#define CQPDF_H

#include <stdbool.h>
#include <stddef.h>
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

/// Takes one JSON object. Returns false to stop.
typedef bool (*QpdfReceiver)(void *context, const char *bytes, size_t count);

typedef struct {
    const void *bytes;
    size_t count;
} QpdfBytes;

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

/// Sends a copy without protection to the receiver, in one piece.
QpdfResult cqpdf_unprotected(const char *source, const char *password, QpdfReceiver receiver, void *context);

/// Tells what the file contains: one object {"file": …}, one {"page": …} for every page and one {"field": …} for
/// every field of a form that has a place on a page. `PDFDescription.swift` knows their entries.
QpdfResult cqpdf_describe(const char *path, const char *password, QpdfReceiver receiver, void *context);

/// Sends every text that is not a part of what a page shows, such as titles, comments, answers and names of files:
/// one object {"key": …, "text": …} for each. The key is that of the dictionary in which the text stands.
QpdfResult cqpdf_texts(const char *path, const char *password, QpdfReceiver receiver, void *context);

/// Writes a changed copy with the same protection. The recipe is a dictionary in the syntax of a PDF file. The
/// pictures for it are the pages of a PDF file in memory. The receiver gets the names of everything that the copy
/// does not have any more. `PDFRecipe.swift` and `PDFLoss.swift` explain both.
QpdfResult cqpdf_change(
    const char *source, const char *password, QpdfBytes recipe, QpdfBytes pictures, const char *target,
    QpdfProgress progress, QpdfReceiver receiver, void *context
);

#ifdef __cplusplus
}
#endif

#endif
