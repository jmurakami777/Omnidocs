import StorageCore
import SwiftUI

extension View {
    /// Files dropped here go into `folder`: moved if they come from OmniDocs, copied if from another app.
    @ViewBuilder func fileDropTarget(_ folder: FilePath?) -> some View {
        if let folder {
            modifier(FileDropTarget(folder: folder))
        } else {
            self
        }
    }
}

private struct FileDropTarget: ViewModifier {
    @Environment(HubModel.self) private var hub
    @State private var isTargeted = false
    let folder: FilePath

    func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.accentColor, lineWidth: 3)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: FileDrag.acceptedTypes, isTargeted: $isTargeted) { providers in
                Task { await accept(providers) }
                return true
            }
    }

    private func accept(_ providers: [NSItemProvider]) async {
        var moved: [FilePath] = [], added: [URL] = []
        for provider in providers {
            if let path = await FileDrag.path(in: provider) {
                moved.append(path)
                continue
            }
            do {
                added.append(try await FileDrag.file(in: provider))
            } catch {
                hub.report(error)
            }
        }
        if !moved.isEmpty { await hub.move(moved, to: folder) }
        if !added.isEmpty {
            await hub.add(added, to: folder)
            FileDrag.removeCopies(added)
        }
    }
}
