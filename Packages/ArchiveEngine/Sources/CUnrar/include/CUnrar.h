// Reads RAR archives for Swift. The work is done by the source code of UnRAR in the folder `unrar`.
//
// Alexander Roshal's licence demands this paragraph here:
// UnRAR source code may be used in any software to handle RAR archives without limitations free of charge,
// but cannot be used to develop RAR (WinRAR) compatible archiver and to re-create RAR compression algorithm,
// which is proprietary. Distribution of modified UnRAR source code in separate form or as a part of other
// software is permitted, provided that full text of this paragraph, starting from "UnRAR source code" words,
// is included in license, or in documentation if license is not available, and in source code comments of
// resulting package.

#ifndef CUNRAR_H
#define CUNRAR_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum __attribute__((enum_extensibility(closed))) RarResult : int32_t {
    RarResultSuccess,
    /// There are no more entries.
    RarResultEnd,
    RarResultNotAnArchive,
    RarResultDamaged,
    RarResultCannotRead,
    /// See `rar_missing_part`.
    RarResultMissingPart,
    RarResultPasswordRequired,
    /// Old archives cannot tell a wrong password from damaged data. That counts as a wrong password.
    RarResultWrongPassword,
    RarResultUnsupported,
    RarResultTooMuchMemory,
    /// The receiver wanted no more data.
    RarResultStopped
} RarResult;

typedef enum __attribute__((enum_extensibility(closed))) RarKind : int32_t {
    RarKindFile,
    RarKindFolder,
    RarKindLink,
    /// A file with the same content as an earlier one. The archive holds only the name of that file.
    RarKindCopy
} RarKind;

/// One file or folder. The texts have no end mark and are valid until the next call for this archive.
typedef struct {
    RarKind kind;
    const uint8_t *name;
    size_t nameLength;
    /// Whether the name is UTF-8. Otherwise the archive does not say how it is written.
    bool isNameUTF8;
    /// The path of the file that a copy stands for, in UTF-8.
    const uint8_t *original;
    size_t originalLength;
    /// -1 when the archive does not say it.
    int64_t size;
    /// As Windows counts: in steps of 100 nanoseconds since the year 1601. 0 when it is unknown.
    uint64_t modified;
    bool isProtected;
} RarEntry;

/// Takes a piece of a file. Returns false to stop.
typedef bool (*RarReceiver)(void *context, const uint8_t *bytes, size_t count);

/// One way through an archive, from the front to the back. Make it, use it and free it on one thread without
/// a call for another archive in between, because UnRAR keeps its error state per thread.
typedef struct RarArchive RarArchive;

/// @param password in UTF-16. UnRAR uses the first 127 units, like WinRAR.
/// @param memoryLimit in megabytes, for unpacking one file.
/// @return NULL when there is no memory left.
RarArchive *rar_create(const char *path, const uint16_t *password, size_t passwordLength, uint32_t memoryLimit);
void rar_free(RarArchive *archive);

/// Starts at the first part, whichever part the path leads to.
/// @param listsOnly much faster for archives whose files are packed as one block, but then nothing can be read.
RarResult rar_open(RarArchive *archive, bool listsOnly);

/// Goes to the next entry. It must then be skipped or read.
RarResult rar_next(RarArchive *archive, RarEntry *entry);
RarResult rar_skip(RarArchive *archive);
/// Unpacks the entry and checks it. Nothing is written to the disk.
RarResult rar_read(RarArchive *archive, RarReceiver receive, void *context);

/// Whether the files are packed as one block. Then an entry can only be read after all entries before it,
/// and `rar_skip` unpacks them too, but cannot be stopped.
bool rar_is_solid(const RarArchive *archive);

/// The files that were opened so far.
size_t rar_part_count(const RarArchive *archive);
const char *rar_part(const RarArchive *archive, size_t index);
/// Where the missing part should be. Empty when its name is unknown.
const char *rar_missing_part(const RarArchive *archive);

#ifdef __cplusplus
}
#endif

#endif
