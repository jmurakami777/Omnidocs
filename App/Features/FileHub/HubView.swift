import QuickLook
import StorageCore
import SwiftUI

/// One window: the sidebar and the folder that is open. On an iPhone both share one column.
struct HubView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
    @State private var hub: HubModel
    @State private var microsoftForms = MicrosoftFormsPage()
    @State private var column = NavigationSplitViewColumn.detail
    /// Files that other apps opened with OmniDocs and that no window has shown yet.
    @Binding private var received: [URL]

    init(services: AppServices, start: FilePath, received: Binding<[URL]>) {
        _received = received
        _hub = State(initialValue: HubModel(
            library: services.library, tools: services.archives, pdf: services.pdf, word: services.word,
            jobs: services.jobs, sheetMeasure: SheetText.measure, slides: .device, start: start
        ))
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            SidebarView(hub: hub, isAlone: width == .compact)
        } detail: {
            NavigationStack(path: $hub.path) {
                // A place in the path can get another folder. Without its own identity the screen would keep
                // the files of the old one.
                root.navigationDestination(for: HubLocation.self) { screen(for: $0).id($0) }
            }
        }
        .environment(hub)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 2) {
                NoticeBar(hub: hub)
                JobBar(center: services.jobs)
            }
            .animation(.snappy, value: hub.notice)
        }
        .archiveQuestions(hub.archives.questions)
        .quickLookPreview($hub.preview)
        .pdfQuestions(hub.pdfQuestions)
        .fullScreenCover(item: $hub.document) { document in
            switch document {
            case .pdf(let model): PDFScreen(model: model, preferences: services.pdf.preferences)
            case .word(let model): WordScreen(model: model)
            case .sheet(let model): SheetScreen(model: model)
            case .slides(let model): SlideScreen(model: model)
            case .form(let model): FormScreen(model: model)
            }
        }
        .alert(hub.problem?.title ?? "", isPresented: showsProblem, presenting: hub.problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
        .task { await hub.follow() }
        .onChange(of: received, initial: true) { _, files in
            if files.isEmpty { return }
            received = []
            Task { for file in files { await hub.receive(file) } }
        }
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
        case .microsoftForms: MicrosoftFormsScreen(page: microsoftForms)
        case .archive(let archive, let folder): ArchiveScreen(archive: archive, folder: folder)
        }
    }

    private var showsProblem: Binding<Bool> {
        Binding { hub.problem != nil } set: { if !$0 { hub.problem = nil } }
    }
}
