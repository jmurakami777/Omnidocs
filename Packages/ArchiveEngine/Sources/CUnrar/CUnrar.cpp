// The bridge between Swift and UnRAR. The files in `unrar` are not changed; what has to be different happens here.
//
// Alexander Roshal's licence demands this paragraph here:
// UnRAR source code may be used in any software to handle RAR archives without limitations free of charge,
// but cannot be used to develop RAR (WinRAR) compatible archiver and to re-create RAR compression algorithm,
// which is proprietary. Distribution of modified UnRAR source code in separate form or as a part of other
// software is permitted, provided that full text of this paragraph, starting from "UnRAR source code" words,
// is included in license, or in documentation if license is not available, and in source code comments of
// resulting package.

#include "include/CUnrar.h"
#include "unrar/rar.hpp"

#include <algorithm>
#include <memory>

// MARK: One error state per thread

// UnRAR has one global object for errors, so two archives could not be read at the same time. Package.swift
// defines `ErrHandler` as a call of this function.
#ifndef ErrHandler
#error "ErrHandler must be defined as (*rar_error_handler())"
#endif

ErrorHandler *rar_error_handler() {
    static thread_local ErrorHandler handler;
    return &handler;
}

// MARK: Names of old archives

/// Names from before RAR 5 are often written in the encoding of the computer that made the archive. UnRAR would
/// read them as UTF-8. Here every byte becomes a code point that no text can contain, so the bytes survive.
static constexpr wchar_t firstRawByte = 0x110000;

static void keepBytes(const char *name, std::wstring &result, ACTW_ENCODING) {
    result.clear();
    for (; *name != 0; name++) result.push_back(firstRawByte + (unsigned char)*name);
}

#define ArcCharToWide keepBytes
#include "unrar/arcread.cpp"
#undef ArcCharToWide

#include "unrar/dll.cpp"

// MARK: The interface for Swift

struct RarArchive {
    std::string path;
    std::vector<wchar_t> password;
    uint32_t memoryLimit = 0;

    DataSet *data = nullptr;
    RARHeaderDataEx header = {};
    std::string name, original;
    std::vector<std::string> parts;
    bool isPartMissing = false;
    std::string missingPart;

    bool hasEntries = false;
    /// Whether bad data can also mean a wrong password.
    bool isPasswordUnproven = false;

    RarReceiver receive = nullptr;
    void *context = nullptr;
    bool isStopped = false;
};

/// Two decoders of UnRAR fill their tables on first use. This does it before two threads can do it at once.
static bool fillTables() {
    Rijndael aes;
    File nothing;
    const std::unique_ptr<ComprDataIO> input(new ComprDataIO);
    input->SetFiles(&nothing, nullptr);
    input->SetPackedSizeToRead(1);
    const std::unique_ptr<Unpack> unpack(new Unpack(input.get()));
    unpack->Init(0x10000, false);
    unpack->SetDestSize(0);
    unpack->DoUnpack(29, false);
    return true;
}

/// Whether the name of a part tells what the others are called. For a renamed part UnRAR makes something up, and
/// can even change a number in the folder.
static bool isNumbered(const Archive &file) {
    if (!file.NewNumbering) return true; // a.rar, a.r00, a.r01
    const std::wstring &path = file.FileName;
    return std::any_of(path.begin() + GetNamePos(path), path.end(), [](wchar_t sign) { return IsDigit(sign); });
}

static int CALLBACK answer(UINT question, LPARAM user, LPARAM first, LPARAM second) {
    RarArchive &archive = *reinterpret_cast<RarArchive *>(user);
    switch (question) {
    case UCM_PROCESSDATA:
        if (archive.receive == nullptr) return 1;
        if (archive.receive(archive.context, reinterpret_cast<const uint8_t *>(first), (size_t)second)) return 1;
        archive.isStopped = true;
        return -1;
    case UCM_NEEDPASSWORDW: {
        if (archive.password.empty() || second < 1) return -1;
        const size_t count = Min(archive.password.size(), (size_t)second - 1);
        wchar_t *buffer = reinterpret_cast<wchar_t *>(first);
        std::copy_n(archive.password.begin(), count, buffer);
        buffer[count] = 0;
        return 1;
    }
    case UCM_CHANGEVOLUMEW:
        return 1; // The same question follows with a path that the system understands.
    case UCM_CHANGEVOLUME:
        if (second == RAR_VOL_NOTIFY) {
            archive.parts.push_back(reinterpret_cast<const char *>(first));
            return 1;
        }
        archive.isPartMissing = true;
        if (isNumbered(archive.data->Arc)) archive.missingPart = reinterpret_cast<const char *>(first);
        return -1;
    default:
        return -1;
    }
}

static RarResult translate(const RarArchive &archive, int code) {
    // With a wrong password a solid archive delivers nonsense first, so this comes before the wish to stop.
    if (code == ERAR_BAD_PASSWORD) return RarResultWrongPassword;
    if (archive.isStopped) return RarResultStopped;
    switch (code) {
    case ERAR_SUCCESS: return RarResultSuccess;
    case ERAR_END_ARCHIVE: return RarResultEnd;
    case ERAR_MISSING_PASSWORD: return RarResultPasswordRequired;
    case ERAR_BAD_DATA: return archive.isPasswordUnproven ? RarResultWrongPassword : RarResultDamaged;
    case ERAR_EOPEN: return archive.isPartMissing ? RarResultMissingPart : RarResultCannotRead;
    case ERAR_EREAD: return RarResultCannotRead;
    case ERAR_UNKNOWN_FORMAT: return RarResultUnsupported;
    case ERAR_NO_MEMORY: case ERAR_LARGE_DICT: case ERAR_USER_LIMIT: return RarResultTooMuchMemory;
    default: return RarResultDamaged;
    }
}

/// No C++ exception may reach Swift.
template <typename Work> static RarResult guarded(const RarArchive &archive, Work work) {
    try {
        return translate(archive, work());
    } catch (const std::bad_alloc &) {
        return RarResultTooMuchMemory;
    } catch (const std::length_error &) {
        return RarResultTooMuchMemory;
    } catch (...) {
        return RarResultDamaged;
    }
}

static void closeFile(RarArchive &archive) {
    if (archive.data != nullptr) RARCloseArchive(archive.data);
    archive.data = nullptr;
}

static int openFile(RarArchive &archive, const std::string &path, bool listsOnly) {
    closeFile(archive);
    RAROpenArchiveDataEx request = {};
    request.ArcName = const_cast<char *>(path.c_str());
    request.OpenMode = listsOnly ? RAR_OM_LIST : RAR_OM_EXTRACT;
    request.Callback = answer;
    request.UserData = reinterpret_cast<LPARAM>(&archive);
    request.MaxAllocate = archive.memoryLimit;
    archive.data = static_cast<DataSet *>(RAROpenArchiveEx(&request));
    archive.parts.assign(1, path);
    if (archive.data == nullptr) return request.OpenResult;

    // Hidden names can only be read with the password. RAR 5 checks it first, older archives do not.
    const Archive &file = archive.data->Arc;
    archive.isPasswordUnproven = file.Encrypted && !(file.Format == RARFMT50 && file.CryptHead.UsePswCheck);
    return ERAR_SUCCESS;
}

/// `FirstVolume` alone is not enough: UnRAR sets it for every part that does not begin in the middle of a file.
static bool isFirstPart(const Archive &file, const std::wstring &firstName) {
    if (!file.Volume) return true;
    if (file.Format == RARFMT50) return file.VolNumber == 0;
    if ((file.MainHead.Flags & MHD_FIRSTVOLUME) != 0) return true;
    return file.FirstVolume && file.FileName == firstName; // Before RAR 3 no part had a mark.
}

RarArchive *rar_create(const char *path, const uint16_t *password, size_t passwordLength, uint32_t memoryLimit) {
    try {
        static const bool isReady = fillTables();
        (void)isReady;
        std::unique_ptr<RarArchive> archive(new RarArchive);
        archive->path = path;
        archive->password.assign(password, password + passwordLength);
        archive->memoryLimit = memoryLimit;
        return archive.release();
    } catch (...) {
        return nullptr;
    }
}

void rar_free(RarArchive *archive) {
    guarded(*archive, [&] {
        closeFile(*archive);
        return ERAR_SUCCESS;
    });
    cleandata(archive->password.data(), archive->password.size() * sizeof(wchar_t));
    delete archive;
}

/// Opens the first part instead when the path leads to another one.
static int openFirstPart(RarArchive &archive, bool listsOnly) {
    int code = openFile(archive, archive.path, listsOnly);
    if (code != ERAR_SUCCESS) return code;
    const std::wstring given = archive.data->Arc.FileName;
    std::wstring first = given;
    if (archive.data->Arc.Volume) VolNameToFirstName(given, first, archive.data->Arc.NewNumbering);
    if (isFirstPart(archive.data->Arc, first)) return ERAR_SUCCESS;

    archive.isPartMissing = true;
    if (first == given || !isNumbered(archive.data->Arc)) return ERAR_EOPEN;
    WideToChar(first, archive.missingPart);
    if (!FileExist(first)) return ERAR_EOPEN;
    code = openFile(archive, std::string(archive.missingPart), listsOnly);
    if (code != ERAR_SUCCESS) return code;
    archive.missingPart.clear();
    if (!isFirstPart(archive.data->Arc, first)) return ERAR_EOPEN;
    archive.isPartMissing = false;
    return ERAR_SUCCESS;
}

RarResult rar_open(RarArchive *archive, bool listsOnly) {
    bool isRecognized = true;
    const RarResult result = guarded(*archive, [&] {
        const int code = openFirstPart(*archive, listsOnly);
        isRecognized = code != ERAR_BAD_ARCHIVE;
        return code;
    });
    return isRecognized ? result : RarResultNotAnArchive;
}

/// Fills in what the header of the current file says.
static void describe(RarArchive &archive, FileHeader &head, RarEntry &entry) {
    const bool isRaw = !head.FileName.empty() && head.FileName[0] >= firstRawByte;
    archive.name.clear();
    archive.original.clear();
    if (isRaw) {
        for (const wchar_t byte : head.FileName) archive.name.push_back((char)(byte - firstRawByte));
    } else {
        WideToUtf(head.FileName, archive.name);
    }

    entry = {};
    switch (head.RedirType) {
    case FSREDIR_NONE:
        entry.kind = head.Dir ? RarKindFolder : RarKindFile;
        break;
    case FSREDIR_HARDLINK: case FSREDIR_FILECOPY: {
        std::wstring original;
        SlashToNative(head.RedirName, original); // WinRAR 5.0 wrote the separators of Windows.
        WideToUtf(original, archive.original);
        entry.kind = RarKindCopy;
        break;
    }
    default:
        entry.kind = RarKindLink;
    }
    entry.name = reinterpret_cast<const uint8_t *>(archive.name.data());
    entry.nameLength = archive.name.size();
    // Old archives say so with a mark. Newer ones are always written this way.
    entry.isNameUTF8 = !isRaw || (head.Flags & LHD_UNICODE) != 0;
    entry.original = reinterpret_cast<const uint8_t *>(archive.original.data());
    entry.originalLength = archive.original.size();
    entry.size = head.UnknownUnpSize ? -1 : head.UnpSize;
    entry.modified = head.mtime.IsSet() ? head.mtime.GetWin() : 0;
    entry.isProtected = head.Encrypted;
}

RarResult rar_next(RarArchive *archive, RarEntry *entry) {
    return guarded(*archive, [&]() -> int {
        FileHeader &head = archive->data->Arc.FileHead;
        // If the names are hidden, the first one that can be read has proven the password.
        if (archive->hasEntries) archive->isPasswordUnproven = false;
        while (true) {
            int code = RARReadHeaderEx(archive->data, &archive->header);
            if (code != ERAR_SUCCESS) return code;
            if (!head.SplitBefore) break;
            // This is the rest of a file that began in the part before, and that file was skipped.
            code = RARProcessFile(archive->data, RAR_SKIP, nullptr, nullptr);
            if (code != ERAR_SUCCESS) return code;
        }
        describe(*archive, head, *entry);
        archive->hasEntries = true;
        archive->isPasswordUnproven = head.Encrypted && !head.UsePswCheck;
        return ERAR_SUCCESS;
    });
}

RarResult rar_skip(RarArchive *archive) {
    return guarded(*archive, [&] { return RARProcessFile(archive->data, RAR_SKIP, nullptr, nullptr); });
}

RarResult rar_read(RarArchive *archive, RarReceiver receive, void *context) {
    archive->receive = receive;
    archive->context = context;
    const RarResult result = guarded(*archive, [&] {
        return RARProcessFile(archive->data, RAR_TEST, nullptr, nullptr);
    });
    archive->receive = nullptr;
    archive->context = nullptr;
    return result;
}

bool rar_is_solid(const RarArchive *archive) {
    return archive->data != nullptr && archive->data->Arc.Solid;
}

size_t rar_part_count(const RarArchive *archive) {
    return archive->parts.size();
}

const char *rar_part(const RarArchive *archive, size_t index) {
    return index < archive->parts.size() ? archive->parts[index].c_str() : nullptr;
}

const char *rar_missing_part(const RarArchive *archive) {
    return archive->missingPart.c_str();
}
