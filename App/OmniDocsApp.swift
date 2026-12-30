import ArchiveEngine
import CoreStorage
import PDFEngine
import PDFWriting
import StorageCore
import SwiftUI

/// The only place that knows the concrete types behind the protocols.
@main
struct OmniDocsApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var launch = LaunchModel(
        archives: Archiver(),
        pdf: PDFServices(
            tools: PDFKitTools(protector: PDFProtector()), changer: PDFChanger(drawing: PDFLookPainter()),
            protector: PDFProtector(), measure: { PDFTextMeasure.size(of: $0, size: $1, width: $2) }
        ),
        signatures: OmniDocsApp.signatures, open: OmniDocsApp.openLibrary
    )

    init() {
        Theme.useSerifTitles()
    }

    var body: some Scene {
        // Every window belongs to a folder, so a folder can also be opened in a window of its own.
        WindowGroup(for: FilePath.self) { $folder in
            RootView(launch: launch, start: folder)
                #if DEBUG
                .preferredColorScheme(DemoFiles.isDark ? .dark : nil)
                #endif
        } defaultValue: {
            FilePath()
        }
    }

    private static var signatures: URL {
        #if DEBUG
        if DemoFiles.isWanted { return .temporaryDirectory.appending(path: "Signatures \(UUID().uuidString).json") }
        #endif
        return .applicationSupportDirectory.appending(path: "Signatures.json")
    }

    private nonisolated static func openLibrary() async throws -> any FileLibrary {
        TemporaryFiles.removeLeftovers()
        #if DEBUG
        if DemoFiles.isWanted { return try await openDemo() }
        #endif
        return try await Library.open(workspace: .documentsDirectory, support: .applicationSupportDirectory)
    }

    #if DEBUG
    private nonisolated static func openDemo() async throws -> any FileLibrary {
        let folder = try DemoFiles.create()
        let library = try await Library.open(
            workspace: folder.appending(path: "Documents"), support: folder.appending(path: "Support")
        )
        try await DemoFiles.pack(in: folder, with: Archiver())
        try await DemoFiles.mark(in: library)
        return library
    }
    #endif
}
