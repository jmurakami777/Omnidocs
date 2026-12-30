import PDFCore
import PDFEngine
import PencilKit
import SwiftUI

/// Chooses a signature that was drawn before, or draws a new one.
struct PDFSignatureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isDrawing = false
    let signatures: PDFSignatures
    let choose: (PDFSignature) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if isDrawing || signatures.all.isEmpty { drawing } else { list }
            }
            .navigationTitle(isDrawing || signatures.all.isEmpty ? "New signature" : "Signatures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task { signatures.load() }
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(signatures.problem ?? "")
        }
    }

    private var drawing: some View {
        PDFSignaturePad { signature in
            signatures.add(signature)
            use(signature)
        }
        // Otherwise a line downwards would close the sheet.
        .interactiveDismissDisabled()
    }

    private var list: some View {
        List {
            Section {
                ForEach(signatures.all) { signature in
                    Button { use(signature) } label: {
                        PDFSignaturePicture(signature: signature)
                            .frame(maxWidth: .infinity, minHeight: 70, maxHeight: 70)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Signature")
                    .listRowBackground(Color.white)
                    .swipeActions { Button("Delete", role: .destructive) { signatures.delete(signature) } }
                }
            } footer: {
                Text(
                    """
                    Signatures stay on this device. They are pictures: they show who has signed, but they do not prove \
                    it like a certificate.
                    """
                )
            }
            Button("New signature", systemImage: "plus") { isDrawing = true }
        }
    }

    private func use(_ signature: PDFSignature) {
        choose(signature)
        dismiss()
    }

    private var showsProblem: Binding<Bool> {
        Binding { signatures.problem != nil } set: { if !$0 { signatures.problem = nil } }
    }
}

private struct PDFSignaturePicture: View {
    let signature: PDFSignature

    var body: some View {
        Canvas { context, size in
            let width = min(size.width, size.height * signature.ratio), height = width / signature.ratio
            let area = PDFArea(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
            for stroke in signature.strokes {
                var path = Path()
                // On a page the points are counted from below.
                path.addLines(stroke.points.map { area.point(at: PDFPoint(x: $0.x, y: 1 - $0.y)).cgPoint })
                let line = StrokeStyle(lineWidth: max(1, stroke.width * width), lineCap: .round, lineJoin: .round)
                context.stroke(path, with: .color(.black), style: line)
            }
        }
    }
}

/// A white field to sign in, with a finger or the Apple Pencil.
private struct PDFSignaturePad: View {
    private static let lineWidth = 3.5

    @State private var canvas = PKCanvasView()
    @State private var isEmpty = true
    let finish: (PDFSignature) -> Void

    var body: some View {
        VStack(spacing: 16) {
            PDFSignatureCanvas(canvas: canvas, lineWidth: Self.lineWidth, isEmpty: $isEmpty)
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
                Button("Use this signature", action: use).buttonStyle(.borderedProminent).disabled(isEmpty)
            }
        }
        .padding()
        .background(Theme.desk)
    }

    private func use() {
        let height = canvas.bounds.height
        let points = canvas.drawing.strokes.map { stroke in
            let places = stroke.path.interpolatedPoints(by: .distance(2)).map(\.location)
            return (places.isEmpty ? stroke.path.map(\.location) : places).map {
                let place = $0.applying(stroke.transform)
                return PDFPoint(x: place.x, y: height - place.y)
            }
        }
        if let signature = PDFSignature(points: points, lineWidth: Self.lineWidth) { finish(signature) }
    }
}

private struct PDFSignatureCanvas: UIViewRepresentable {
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
