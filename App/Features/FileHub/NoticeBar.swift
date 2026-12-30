import SwiftUI

/// Tells that new files are ready and leads to them. It goes away by itself.
struct NoticeBar: View {
    private static let duration = Duration.seconds(6)

    let hub: HubModel

    var body: some View {
        if let notice = hub.notice {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                Text(notice.message)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hub.location != .folder(notice.folder) {
                    Button("Show") {
                        hub.notice = nil
                        hub.show(notice.folder)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
            .floatingBar()
            .task(id: notice) {
                AccessibilityNotification.Announcement(notice.message).post()
                try? await Task.sleep(for: Self.duration)
                if hub.notice == notice { hub.notice = nil }
            }
        }
    }
}
