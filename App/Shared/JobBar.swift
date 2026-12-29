import SwiftUI

/// Long work that is going on, with a button to stop it. It stays visible on every screen.
struct JobBar: View {
    let center: JobCenter

    var body: some View {
        VStack(spacing: 10) {
            ForEach(center.visibleJobs) { job in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(job.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let fraction = job.fraction {
                            ProgressView(value: min(max(fraction, 0), 1))
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                    }
                    Button("Stop", systemImage: "xmark.circle.fill") { center.cancel(job.id) }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .foregroundStyle(Theme.quiet)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Stop \(job.title)")
                }
                .padding(.leading, 16)
                .padding(.vertical, 6)
                .padding(.trailing, 6)
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 16)
        .padding(.bottom, center.visibleJobs.isEmpty ? 0 : 8)
        .animation(.snappy, value: center.visibleJobs.map(\.id))
    }
}

/// Lets jobs finish: the screen stays on, and iOS grants some time after the user leaves the app.
@MainActor
final class JobKeeper {
    private var token = UIBackgroundTaskIdentifier.invalid

    func update(isBusy: Bool) {
        UIApplication.shared.isIdleTimerDisabled = isBusy
        if !isBusy {
            end()
        } else if token == .invalid {
            token = UIApplication.shared.beginBackgroundTask(withName: "Jobs") { [weak self] in self?.end() }
        }
    }

    private func end() {
        guard token != .invalid else { return }
        UIApplication.shared.endBackgroundTask(token)
        token = .invalid
    }
}
