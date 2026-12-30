import GRDB
import StorageCore

/// SQL for a file, or a folder with everything in it. The paths inside "a" are those between "a/" and "a0",
/// because 0 is the character after the slash. Unlike LIKE, this needs no escaping and uses the index.
struct Subtree {
    let condition: String
    let arguments: StatementArguments

    init(_ path: FilePath) {
        let place = path.place.description
        guard !path.isRoot else {
            condition = "place = ?"
            arguments = [place]
            return
        }
        condition = "place = ? AND (path = ? OR (path >= ? AND path < ?))"
        arguments = [place, path.key, path.key + "/", path.key + "0"]
    }

    /// Without the folder itself.
    init(inside folder: FilePath) {
        let place = folder.place.description
        guard !folder.isRoot else {
            condition = "place = ?"
            arguments = [place]
            return
        }
        condition = "place = ? AND path >= ? AND path < ?"
        arguments = [place, folder.key + "/", folder.key + "0"]
    }
}
