import Foundation

/// One value of a table.
public enum TableValue: Equatable, Sendable {
    case empty
    case text(String)
    case number(Double)
    /// A day with its time, as the clock on the wall shows it.
    case date(Date)
}

/// Rows and columns that become a sheet or a CSV file.
public struct DataTable: Equatable, Sendable {
    public struct Column: Equatable, Sendable {
        public var title: String
        /// In letters of the usual size.
        public var width: Double

        public init(_ title: String, width: Double = 24) {
            self.title = title
            self.width = width
        }
    }

    public var name: String
    public var columns: [Column]
    /// A row can be shorter than the others.
    public var rows: [[TableValue]]

    public init(name: String, columns: [Column], rows: [[TableValue]]) {
        self.name = name
        self.columns = columns
        self.rows = rows
    }
}
