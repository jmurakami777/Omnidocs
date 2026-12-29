import QuickLook
import StorageCore
import SwiftUI

/// One window: the sidebar and the folder that is open. On an iPhone both share one column.
struct HubView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
    @State private var hub: HubModel
    @State private var column = NavigationSplitViewColumn.detail

    init(services: AppServices, start: FilePath) {
        _hub = State(initialValue: HubModel(library: services.library, jobs: services.jobs, start: start))
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            SidebarView(hub: hub, isAlone: width == .compact)
        } detail: {
            NavigationStack(path: $hub.path) {
                root.navigationDestination(for: HubLocation.self) { screen(for: $0) }
            }
        }
        .environment(hub)
        .safeAreaInset(edge: .bottom) { JobBar(center: services.jobs) }
        .quickLookPreview($hub.preview)
        .alert("This did not work", isPresented: showsProblem, presenting: hub.problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
        .task { await hub.follow() }
        .onOpenURL { file in Task { await hub.receive(file) } }
        .onChange(of: hub.section) { _, section in
            if section != nil { column = .detail }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await hub.refresh() } }
        }
        .onChange(of: services.jobs.jobs.isEmpty) { _, isEmpty in services.keeper.update(isBusy: !isEmpty) }
    }

    @ViewBuilder private var root: some View {
        if let section = hub.section {
            screen(for: section).id(section)
        } else {
            ContentUnavailableView("Choose a folder", systemImage: "folder")
        }
    }

    @ViewBuilder private func screen(for location: HubLocation) -> some View {
        switch location {
        case .folder(let path): FolderScreen(source: .folder(path), services: services)
        case .collection(let collection): FolderScreen(source: .collection(collection), services: services)
        case .trash: TrashScreen(services: services, hub: hub)
        }
    }

    private var showsProblem: Binding<Bool> {
        Binding { hub.problem != nil } set: { if !$0 { hub.problem = nil } }
    }
}
