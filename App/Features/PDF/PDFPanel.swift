import PDFCore
import PDFEngine
import SwiftUI

/// Small pictures of all pages, the table of contents, the user's bookmarks and what the search has found.
/// A column on the iPad, a sheet on the iPhone.
struct PDFPanel: View {
    enum Tab: String, Identifiable {
        case pages, contents, bookmarks, results

        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    @Environment(\.horizontalSizeClass) private var width
    let model: PDFModel
    @Binding var tab: Tab
    let isSearching: Bool
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $tab) {
                ForEach(tabs) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
            switch tab {
            case .pages: PDFThumbnails(model: model, go: go)
            case .contents: contents
            case .bookmarks: PDFBookmarks(model: model, go: go)
            case .results: results
            }
        }
        .background(Theme.desk)
        .onChange(of: isSearching) { _, isSearching in
            if !isSearching, tab == .results { tab = .pages }
        }
    }

    private var tabs: [Tab] { [.pages, .contents, .bookmarks] + (isSearching ? [.results] : []) }

    /// On the iPhone the panel covers the page that the user wants to see.
    private func go(_ page: Int) {
        model.go(to: page)
        if width == .compact { close() }
    }

    // MARK: Contents

    @ViewBuilder private var contents: some View {
        if model.info.contents.isEmpty {
            ContentUnavailableView(
                "No table of contents", systemImage: "list.bullet.indent",
                description: Text("The author has not added one. You can add bookmarks of your own.")
            )
        } else {
            List(model.info.contents, children: \.children) { entry in line(entry) }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
        }
    }

    private func line(_ entry: PDFEntry) -> some View {
        let page = entry.page.map { model.info.title(of: $0) } ?? ""
        return Button {
            if let page = entry.page { go(page) }
        } label: {
            LabeledContent(entry.title, value: page).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(entry.page == nil)
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let search = model.search
        if search.hits.isEmpty {
            if search.isRunning {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    search.hasFoundNothing ? "Nothing found" : "Search in this file", systemImage: "magnifyingglass"
                )
            }
        } else {
            List {
                ForEach(search.hits) { hit in line(hit, isCurrent: hit.id == search.current?.id) }
                if search.hasMore {
                    Text("Only the first \(search.hits.count) places are shown. One more word makes the list shorter.")
                        .font(.footnote)
                        .foregroundStyle(Theme.quiet)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func line(_ hit: PDFHit, isCurrent: Bool) -> some View {
        Button {
            model.search.show(hit)
            if width == .compact { close() }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(hit.excerpt.styled).font(.footnote).lineLimit(3)
                Text("Page \(model.info.title(of: hit.page))").font(.caption).foregroundStyle(Theme.quiet)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(isCurrent ? Color.accentColor.opacity(0.14) : .clear)
    }
}

// MARK: Pages

private struct PDFThumbnails: View {
    let model: PDFModel
    let go: (Int) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 16) {
                    ForEach(0..<model.info.pageCount, id: \.self) { page in
                        Button { go(page) } label: {
                            PDFThumbnail(model: model, page: page, isCurrent: page == model.page)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Page \(model.info.title(of: page))")
                        .accessibilityAddTraits(page == model.page ? .isSelected : [])
                    }
                }
                .padding()
            }
            .onAppear { scroll.scrollTo(model.page, anchor: .center) }
        }
    }
}

private struct PDFThumbnail: View {
    private struct Source: Equatable {
        let stage: PDFStage.ID?
        let page: Int
    }

    private static let size = CGSize(width: 220, height: 300)

    @State private var image: UIImage?
    let model: PDFModel
    let page: Int
    let isCurrent: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Rectangle().fill(Theme.paper).aspectRatio(0.72, contentMode: .fit)
                }
            }
            .clipShape(.rect(cornerRadius: 3))
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .stroke(isCurrent ? Color.accentColor : Theme.paperEdge, lineWidth: isCurrent ? 3 : 1)
            }
            Text(model.info.title(of: page))
                .font(.caption)
                .monospacedDigit()
                .fontWeight(isCurrent ? .bold : .regular)
                .foregroundStyle(isCurrent ? Color.accentColor : Theme.quiet)
        }
        .contentShape(.rect)
        .task(id: Source(stage: model.stage?.id, page: page)) {
            image = await (model.stage?.file as? any PDFDrawing)?.thumbnail(of: page, size: Self.size)
        }
    }
}

// MARK: Bookmarks

private struct PDFBookmarks: View {
    @State private var renamed: PDFMemory.Bookmark?
    @State private var title = ""
    let model: PDFModel
    let go: (Int) -> Void

    var body: some View {
        if model.bookmarks.isEmpty {
            ContentUnavailableView(
                "No bookmarks", systemImage: "bookmark",
                description: Text("The button under the page adds one. Bookmarks stay on this device.")
            )
        } else {
            List {
                ForEach(model.bookmarks) { bookmark in
                    Button { go(bookmark.page) } label: {
                        LabeledContent(bookmark.title, value: model.info.title(of: bookmark.page))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", role: .destructive) { Task { await model.remove(bookmark) } }
                        Button("Rename") { rename(bookmark) }
                    }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { rename(bookmark) }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            Task { await model.remove(bookmark) }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .alert("Rename the bookmark", isPresented: isRenaming, presenting: renamed) { bookmark in
                TextField("Name", text: $title)
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await model.rename(bookmark, to: title) } }
            }
        }
    }

    private func rename(_ bookmark: PDFMemory.Bookmark) {
        title = bookmark.title
        renamed = bookmark
    }

    private var isRenaming: Binding<Bool> {
        Binding { renamed != nil } set: { if !$0 { renamed = nil } }
    }
}
