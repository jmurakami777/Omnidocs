import Foundation

/// Work on files, without any knowledge of tags or windows.
/// Every function blocks until it is done.
public enum FileOperations {
    private static let maximumNumber = 10_000

    public static func createFolder(named typed: String, in folder: URL) throws -> URL {
        let name = try FileName.validated(typed)
        let target = folder.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        } catch {
            throw StorageError(error, name: name)
        }
        return target
    }

    public static func rename(_ item: URL, to typed: String) throws -> URL {
        let name = try FileName.validated(typed)
        let oldName = item.lastPathComponent
        guard name != oldName else { return item }

        let folder = item.deletingLastPathComponent()
        let target = folder.appendingPathComponent(name)
        do {
            do {
                try FileManager.default.moveItem(at: item, to: target)
            } catch let error as CocoaError
                where error.code == .fileWriteFileExists && name.lowercased() == oldName.lowercased() {
                // Where case does not count, "Report" and "report" are the same file.
                try changeCase(of: item, to: target)
            }
            return target
        } catch {
            let error = StorageError(error, name: oldName)
            throw error == .nameTaken(oldName) ? .nameTaken(name) : error
        }
    }

    private static func changeCase(of item: URL, to target: URL) throws {
        let between = item.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
        try FileManager.default.moveItem(at: item, to: between)
        do {
            try FileManager.default.moveItem(at: between, to: target)
        } catch {
            try FileManager.default.moveItem(at: between, to: item)
            throw error
        }
    }

    /// If the name is taken, the file gets a number.
    ///
    /// Tries one name after the other. Checking first which name is free would leave a gap
    /// in which another app can take it.
    public static func move(_ item: URL, into folder: URL, as name: String? = nil) throws -> URL {
        let name = name ?? item.lastPathComponent
        let isFolder = isFolder(item)
        for number in 1...maximumNumber {
            let target = folder.appendingPathComponent(FileName.numbered(name, number, isFolder: isFolder))
            do {
                try FileManager.default.moveItem(at: item, to: target)
                return target
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            } catch {
                throw StorageError(error, name: name)
            }
        }
        throw StorageError.nameTaken(name)
    }

    public static func copy(_ item: URL, into folder: URL, as name: String? = nil) throws -> URL {
        let work = try WorkFolder(for: folder)
        defer { work.remove() }
        return try move(work.copy(item), into: folder, as: name)
    }

    /// Puts a new version in the place of a file in one step, so that nobody ever sees half of it. What other
    /// apps attached to the file stays. This is the only function that overwrites something.
    public static func replace(_ file: URL, with new: URL) throws {
        do {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: new)
        } catch {
            throw StorageError(error, name: file.lastPathComponent)
        }
    }

    public static func remove(_ item: URL) throws {
        do {
            try FileManager.default.removeItem(at: item)
        } catch {
            throw StorageError(error, name: item.lastPathComponent)
        }
    }

    public static func isFolder(_ item: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: item.path, isDirectory: &isFolder) && isFolder.boolValue
    }
}
