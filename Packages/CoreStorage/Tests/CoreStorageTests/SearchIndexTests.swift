import Foundation
import GRDB
import StorageCore
import Testing

/// Probe for milestone 1.6: does the SQLite of the system have the index we need?
struct SearchIndexTests {
    @Test(arguments: [
        ("çözgüt", 1), ("COZGUT", 1), ("ёжик", 2), ("ежик", 2), ("война", 2), ("보고서", 3), ("고서를", 3),
    ])
    func findsPartsOfWords(query: String, expected: Int64) throws {
        let texts = ["Türkmençe çözgüt № 5", "Ёжик читает «Война\u{301} и мир»", "새 보고서를 보냈습니다"]
        let database = try DatabaseQueue()
        let found = try database.write { database in
            try database.execute(sql: """
                CREATE VIRTUAL TABLE page USING fts5(text, tokenize = 'trigram case_sensitive 1')
                """)
            for text in texts {
                try database.execute(sql: "INSERT INTO page (text) VALUES (?)", arguments: [SearchText.folded(text)])
            }
            return try Int64.fetchAll(
                database, sql: "SELECT rowid FROM page WHERE page MATCH ?",
                arguments: ["\"\(SearchText.folded(query))\""]
            )
        }
        #expect(found == [expected])
    }
}
