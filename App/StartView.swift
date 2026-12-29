import SwiftUI

/// Stands in until the file hub arrives in milestone 1.3.
struct StartView: View {
    var body: some View {
        ContentUnavailableView(
            "OmniDocs",
            systemImage: "archivebox",
            description: Text("The file hub is on its way.")
        )
    }
}

#Preview {
    StartView()
}
