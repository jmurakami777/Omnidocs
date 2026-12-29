import Foundation
import TextCore
import Testing

struct EncodingGuessTests {
    /// "Справка" and "보고서" in the encodings of Windows.
    private let russian: [UInt8] = [0xD1, 0xEF, 0xF0, 0xE0, 0xE2, 0xEA, 0xE0]
    private let korean: [UInt8] = [0xBA, 0xB8, 0xB0, 0xED, 0xBC, 0xAD]
    private let candidates: [String.Encoding] = [.windowsCP1252, .windowsCP1251, .korean]

    @Test func findsTheBestCandidate() {
        #expect(EncodingGuess.best(of: candidates, for: [russian]) == .windowsCP1251)
        #expect(EncodingGuess.best(of: candidates, for: [korean]) == .korean)
        #expect(EncodingGuess.best(of: [], for: [korean]) == nil)
        #expect(EncodingGuess.best(of: candidates, for: [Array("plain".utf8)]) == nil)
    }

    @Test func toleratesSomeDamage() {
        let samples = Array(repeating: korean, count: 19) + [[0xBA, 0x20]]
        #expect(EncodingGuess.best(of: [.korean], for: samples) == nil)
        #expect(EncodingGuess.best(of: [.korean], for: samples, tolerance: 0.05) == .korean)
        #expect(EncodingGuess.best(of: [.korean], for: samples, tolerance: 0.04) == nil)
    }
}
