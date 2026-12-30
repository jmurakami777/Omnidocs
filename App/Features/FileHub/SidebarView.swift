import StorageCore
import SwiftUI

struct SidebarView: View {
    @Bindable var hub: HubModel
    /// On an iPhone the sidebar is a screen of its own and looks like the other screens.
    let isAlone: Bool
    @State private var isAddingFolder = false
    @State private var showsAbout = false
    @State private var editedTag: TagDraft?

    var body: some View {
        List(selection: $hub.section) {
            sections.listRowBackground(isAlone ? Theme.paper : nil)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.desk)
        .navigationTitle("OmniDocs")
        .toolbar {
            Button("About OmniDocs", systemImage: "info.circle") { showsAbout = true }
        }
        .fileImporter(isPresented: $isAddingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): Task { await hub.addPlace(folder) }
            case .failure(let error): hub.report(error)
            }
        }
        .sheet(isPresented: $showsAbout) { AboutView() }
        .sheet(item: $editedTag) { draft in
            TagEditor(draft: draft) { changed in Task { await save(changed) } }
        }
    }

    @ViewBuilder private var sections: some View {
        Section {
            link(.files, "folder").fileDropTarget(FilePath())
            link(.collection(.recents), "clock")
            link(.collection(.favourites), "star")
            link(.trash, "trash").accessibilityIdentifier("sidebar.trash")
        }
        Section("Other places") {
            ForEach(hub.folders) { place in
                link(.folder(place.path), "folder.badge.person.crop")
                    .fileDropTarget(place.path)
                    .contextMenu {
                        Button("Remove from OmniDocs", systemImage: "minus.circle") {
                            Task { await hub.removePlace(place) }
                        }
                    }
            }
            link(.microsoftForms, "globe").accessibilityIdentifier("sidebar.microsoftForms")
            Button("Add a folder", systemImage: "plus") { isAddingFolder = true }
        }
        Section("Tags") {
            ForEach(hub.tags) { tag in tagLink(tag) }
            Button("New tag", systemImage: "plus") { editedTag = TagDraft() }
        }
    }

    private func link(_ location: HubLocation, _ symbol: String) -> some View {
        NavigationLink(value: location) { Label(hub.title(of: location), systemImage: symbol) }
    }

    private func tagLink(_ tag: Tag) -> some View {
        NavigationLink(value: HubLocation.collection(.tag(tag.id))) {
            Label {
                Text(tag.name)
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(tag.color.color)
            }
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { editedTag = TagDraft(tag) }
            Button("Delete", systemImage: "trash", role: .destructive) { Task { await hub.delete(tag) } }
        }
    }

    private func save(_ draft: TagDraft) async {
        if let tag = draft.tag {
            await hub.update(Tag(id: tag.id, name: draft.name, color: draft.color))
        } else {
            _ = await hub.createTag(named: draft.name, color: draft.color)
        }
    }
}
