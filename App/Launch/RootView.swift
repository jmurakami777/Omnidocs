import StorageCore
import SwiftUI

struct RootView: View {
    /// iOS hands over a file only once, and that can be before the file storage is open.
    @State private var received: [URL] = []
    let launch: LaunchModel
    let start: FilePath

    var body: some View {
        content.onOpenURL { received.append($0) }
    }

    @ViewBuilder private var content: some View {
        switch launch.state {
        case .opening:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.desk)
        case .ready(let services):
            HubView(services: services, start: start, received: $received)
                .environment(services)
        case .failed(let message):
            ContentUnavailableView {
                Label("Your files could not be opened", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { Task { await launch.start() } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
