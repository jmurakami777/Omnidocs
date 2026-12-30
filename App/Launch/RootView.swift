import StorageCore
import SwiftUI

struct RootView: View {
    let launch: LaunchModel
    let start: FilePath

    var body: some View {
        switch launch.state {
        case .opening:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.desk)
        case .ready(let services):
            HubView(services: services, start: start)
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
