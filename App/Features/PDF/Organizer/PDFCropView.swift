import PDFCore
import PDFEngine
import SwiftUI

/// Drags the edges of the part of a page that stays visible.
struct PDFCropView: View {
    private static let space = NamedCoordinateSpace.named("page")

    @Environment(\.dismiss) private var dismiss
    @State private var draft: PDFCropDraft
    /// Where the dot was when the finger took it.
    @State private var start: PDFPoint?
    private let picture: PDFPagePicture
    /// Nil for the whole page.
    private let crop: (PDFArea?) -> Void

    init(draft: PDFCropDraft, picture: PDFPagePicture, crop: @escaping (PDFArea?) -> Void) {
        _draft = State(initialValue: draft)
        self.picture = PDFPagePicture(
            organizer: picture.organizer, page: picture.page, isWhole: true, size: CGSize(width: 1_000, height: 1_000)
        )
        self.crop = crop
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { room in page(in: room.size) }
                    .padding(28)
                Text("What you cut off is only hidden. It stays in the file, so black out what nobody may see.")
                    .font(.footnote)
                    .foregroundStyle(Theme.quiet)
                    .padding(.horizontal, 28)
                    .padding(.bottom)
            }
            .background(Theme.desk)
            .navigationTitle("Crop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Whole page") { draft.reset() }.disabled(draft.result == nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crop") {
                        crop(draft.result)
                        dismiss()
                    }
                }
            }
        }
        // Otherwise a dot that goes down would close the sheet.
        .interactiveDismissDisabled()
    }

    private func page(in room: CGSize) -> some View {
        let size = draft.page.area.size(turn: draft.page.turn)
        let scale = max(0.01, min(Double(room.width) / size.width, Double(room.height) / size.height))
        let placement = PDFPlacement(draft.page, width: size.width * scale)
        let whole = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        let part = placement.place(of: draft.area).rect
        return ZStack(alignment: .topLeading) {
            picture.frame(width: whole.width, height: whole.height)
            Path { path in
                path.addRect(whole)
                path.addRect(part)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
            Path(part).stroke(Color.accentColor, lineWidth: 2)
            ForEach(PDFCropDraft.Handle.all) { handle in dot(handle, placement) }
        }
        .frame(width: whole.width, height: whole.height)
        .coordinateSpace(Self.space)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dot(_ handle: PDFCropDraft.Handle, _ placement: PDFPlacement) -> some View {
        let place = draft.place(of: handle, in: placement)
        return Circle()
            .fill(Color.white)
            .stroke(Color.accentColor, lineWidth: 2.5)
            .frame(width: 16, height: 16)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: Self.space)
                    .onChanged { finger in
                        let start = start ?? place
                        self.start = start
                        let way = finger.translation
                        let next = PDFPoint(x: start.x + way.width, y: start.y + way.height)
                        draft.drag(handle, to: next, in: placement)
                    }
                    .onEnded { _ in start = nil }
            )
            .accessibilityElement()
            .accessibilityLabel(handle.title)
            .accessibilityHint("Swipe up or down to move it")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: draft.move(handle, outwardsBy: 18)
                case .decrement: draft.move(handle, outwardsBy: -18)
                @unknown default: break
                }
            }
            .position(place.cgPoint)
    }
}
