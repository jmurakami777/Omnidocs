public enum FileKind: String, CaseIterable, Codable, Sendable {
    case folder, archive, pdf, word, sheet, slides, form, text, image, video, audio, other

    /// `fileExtension` without the dot, in any case.
    public init(fileExtension: String) {
        self = Self.kinds[fileExtension.lowercased()] ?? .other
    }

    private static let extensions: [FileKind: [String]] = [
        .archive: ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"],
        .pdf: ["pdf"],
        .word: ["docx", "doc", "docm", "dotx", "odt", "pages", "rtf"],
        .sheet: ["xlsx", "xls", "xlsm", "csv", "tsv", "ods", "numbers"],
        .slides: ["pptx", "ppt", "pptm", "potx", "potm", "ppsx", "ppsm", "odp", "key"],
        .form: ["omniform"],
        .text: ["txt", "md", "log", "json", "xml", "html", "htm", "yml", "yaml"],
        .image: ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "svg"],
        .video: ["mp4", "mov", "m4v", "avi", "mkv", "webm"],
        .audio: ["mp3", "m4a", "wav", "aac", "flac", "ogg"],
    ]

    private static let kinds: [String: FileKind] = extensions.reduce(into: [:]) { result, pair in
        for name in pair.value { result[name] = pair.key }
    }
}
