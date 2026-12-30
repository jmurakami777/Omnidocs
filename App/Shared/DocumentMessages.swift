import SwiftUI

/// What is being done, and what the user should know, above the lower edge of a document.
struct DocumentMessages: View {
    @Binding var notice: String?
    let jobs: JobCenter

    var body: some View {
        VStack(spacing: 2) {
            if let notice {
                HStack(alignment: .top, spacing: 12) {
                    Text(notice)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    Button("Close the message", systemImage: "xmark.circle.fill") { self.notice = nil }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .foregroundStyle(Theme.quiet)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .floatingBar()
                .task(id: notice) { AccessibilityNotification.Announcement(notice).post() }
            }
            JobBar(center: jobs)
        }
        .animation(.snappy, value: notice)
    }
}
