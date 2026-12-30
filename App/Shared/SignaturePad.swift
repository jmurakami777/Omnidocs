import PencilKit
import SwiftUI

/// A white field to sign in, with a finger or the Apple Pencil.
struct SignaturePad: View {
    nonisolated static let lineWidth = 3.5

    @State private var canvas = PKCanvasView()
    @State private var isEmpty = true
    /// Gets the lines and the size of the field.
    let finish: (PKDrawing, CGSize) -> Void

    var body: some View {
        VStack(spacing: 16) {
            SignatureCanvas(canvas: canvas, lineWidth: Self.lineWidth, isEmpty: $isEmpty)
                .background(Color.white)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(Theme.paperEdge, lineWidth: 1) }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Theme.paperEdge).frame(height: 1).padding(.horizontal, 24).padding(.bottom, 44)
                }
                .frame(minHeight: 160)
                .accessibilityIdentifier("signature pad")
            HStack {
                Button("Start again") { canvas.drawing = PKDrawing() }.disabled(isEmpty)
                Spacer()
                Button("Use this signature") { finish(canvas.drawing, canvas.bounds.size) }
                    .buttonStyle(.borderedProminent)
                    .disabled(isEmpty)
            }
        }
        .padding()
        .background(Theme.desk)
    }
}

private struct SignatureCanvas: UIViewRepresentable {
    let canvas: PKCanvasView
    let lineWidth: Double
    @Binding var isEmpty: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isEmpty: $isEmpty) }

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.delegate = context.coordinator
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.tool = PKInkingTool(.monoline, color: .black, width: lineWidth)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        @Binding private var isEmpty: Bool

        init(isEmpty: Binding<Bool>) {
            _isEmpty = isEmpty
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            isEmpty = canvasView.drawing.strokes.isEmpty
        }
    }
}
