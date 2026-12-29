import Foundation
import Testing
import UnrarKit

/// Probe for milestone 1.5: can Swift use UnRAR's own interface?
struct RarInterfaceTests {
    @Test func swiftReachesTheInterface() throws {
        var path = Array(Sample.url("multipart.part01.rar").path.utf8CString)
        var names: [String] = []
        var volumes: [String] = []

        try path.withUnsafeMutableBufferPointer { path in
            try withUnsafeMutablePointer(to: &volumes) { volumes in
                var archive = RAROpenArchiveDataEx()
                archive.ArcName = path.baseAddress
                archive.OpenMode = UInt32(RAR_OM_EXTRACT)
                archive.UserData = Int(bitPattern: volumes)
                archive.Callback = { message, user, first, second in
                    if message == UCM_CHANGEVOLUME.rawValue, second == Int(RAR_VOL_NOTIFY),
                       let volumes = UnsafeMutablePointer<[String]>(bitPattern: user),
                       let name = UnsafePointer<CChar>(bitPattern: first) {
                        volumes.pointee.append(String(cString: name))
                    }
                    return second == Int(RAR_VOL_ASK) && message == UCM_CHANGEVOLUME.rawValue ? -1 : 1
                }
                let handle = try #require(RAROpenArchiveEx(&archive))
                defer { RARCloseArchive(handle) }

                var header = RARHeaderDataEx()
                while RARReadHeaderEx(handle, &header) == ERAR_SUCCESS {
                    if header.Flags & UInt32(RHDF_SPLITBEFORE) == 0 {
                        names.append(withUnsafeBytes(of: header.FileNameW) { bytes in
                            String(String.UnicodeScalarView(
                                bytes.bindMemory(to: UInt32.self).prefix { $0 != 0 }.compactMap(Unicode.Scalar.init)
                            ))
                        })
                    }
                    #expect(RARProcessFileW(handle, Int32(RAR_TEST), nil, nil) == ERAR_SUCCESS)
                }
            }
        }
        #expect(names.map { URL(fileURLWithPath: $0).lastPathComponent } == ["bsdcat_test", "bsdtar_test"])
        #expect(volumes.count == 7)
    }
}
