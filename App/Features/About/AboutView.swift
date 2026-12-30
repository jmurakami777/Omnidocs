import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var licences = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 18) {
                        FileIcon(kind: .word, label: "Omni", width: 58)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("OmniDocs").font(.system(.largeTitle, design: .serif, weight: .bold))
                            Text("Version \(version)").foregroundStyle(Theme.quiet)
                        }
                    }
                    Text("""
                        Everything happens on this device. OmniDocs has no account, no advertising and no \
                        statistics, and it sends your files nowhere.
                        """)
                        .font(.system(.title3, design: .serif))
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Software by others").font(.headline)
                        Text(licences)
                            .font(.footnote)
                            .foregroundStyle(Theme.quiet)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.desk)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { licences = await Self.readLicences() }
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    /// Runs outside the main actor, because it reads a file.
    private nonisolated static func readLicences() async -> String {
        guard let file = Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "md") else { return "" }
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }
}
