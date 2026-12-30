import Foundation

extension URL {
    /// The free space on the volume, or nothing when the place does not tell.
    var freeSpace: Int64? {
        #if canImport(Darwin)
        // Counts what iOS would clear away for something the user wants.
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        let space = try? resourceValues(forKeys: [key]).volumeAvailableCapacityForImportantUsage
        #else
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path)
        let space = (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
        #endif
        // Cloud services and network drives say 0 when they do not know.
        return space.flatMap { $0 > 0 ? $0 : nil }
    }
}
