import Foundation
import StorageCore

extension FileItem {
    /// Empty for a folder, because counting everything inside can take long.
    var sizeText: String {
        isFolder ? "" : size.formatted(.byteCount(style: .file))
    }

    var dateText: String {
        modified?.formatted(date: .abbreviated, time: .shortened) ?? ""
    }

    /// Fits into a narrow line: the time for today, the day for everything else.
    var shortDateText: String {
        guard let modified else { return "" }
        let isToday = Calendar.current.isDateInToday(modified)
        return modified.formatted(date: isToday ? .omitted : .abbreviated, time: isToday ? .shortened : .omitted)
    }

    var shortDetail: String {
        [sizeText, shortDateText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What VoiceOver reads for a file.
    var spokenDescription: String {
        let parts = [
            name, isFolder ? "Folder" : sizeText, dateText,
            isFavourite ? "Favourite" : "",
            tags.isEmpty ? "" : "Tags: " + tags.map(\.name).joined(separator: ", "),
            isDownloaded ? "" : "Not downloaded",
        ]
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension SearchResults {
    /// What the list leaves out. Nobody should miss a file without knowing why.
    var notes: [String] {
        var notes: [String] = []
        if hasMore {
            notes.append("Only the first \(hits.count) files are shown. One more word makes the list shorter.")
        }
        if partlyRead == 1 { notes.append("One file is so long that only its beginning was searched.") }
        if partlyRead > 1 { notes.append("\(partlyRead) files are so long that only their beginning was searched.") }
        if unread > 0 {
            let files = unread == 1 ? "One file was" : "\(unread) files were"
            notes.append("\(files) searched by name only. The text could not be read, or there is no room for it.")
        }
        return notes
    }
}
