import Foundation
import TextCore

/// The encodings in which older tools store file names. The user can choose one when the guess is wrong.
public enum NameEncoding: String, CaseIterable, Identifiable, Sendable {
    case unicode, korean, russianDOS, russianWindows, turkmen, turkish, western, japanese, chinese

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unicode: "Unicode"
        case .korean: "Korean"
        case .russianDOS: "Russian (DOS)"
        case .russianWindows: "Russian (Windows)"
        case .turkmen: "Turkmen, Central European"
        case .turkish: "Turkish"
        case .western: "Western European"
        case .japanese: "Japanese"
        case .chinese: "Chinese"
        }
    }

    /// nil when the bytes make no sense in this encoding.
    public func decode(_ bytes: [UInt8]) -> String? {
        String(data: Data(bytes), encoding: encoding)
    }

    /// Old tools use the encodings of DOS, also on Windows.
    var encoding: String.Encoding {
        switch self {
        case .unicode: .utf8
        case .korean: .korean
        case .russianDOS: .russianDOS
        case .russianWindows: .windowsCP1251
        case .turkmen: .centralEuropeanDOS
        case .turkish: .turkishDOS
        case .western: .westernDOS
        case .japanese: .japaneseWindows
        case .chinese: .chineseWindows
        }
    }
}
