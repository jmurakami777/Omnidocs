import Foundation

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

    /// The numbers belong to code pages of Windows and are the same in every version of Foundation.
    private var encoding: String.Encoding {
        switch self {
        case .unicode: .utf8
        case .russianWindows: .windowsCP1251
        case .western: .init(rawValue: 0x8000_0400) // 437
        case .turkmen: .init(rawValue: 0x8000_0412) // 852
        case .turkish: .init(rawValue: 0x8000_0414) // 857
        case .russianDOS: .init(rawValue: 0x8000_0419) // 866
        case .japanese: .init(rawValue: 0x8000_0420) // 932
        case .chinese: .init(rawValue: 0x8000_0421) // 936
        case .korean: .init(rawValue: 0x8000_0422) // 949
        }
    }
}
