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
        SignaturePad { drawing, size in
            guard let signature = PDFSignature(drawing, height: size.height) else { return }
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

extension PDFSignature {
    /// - Parameter height: of the field that it was drawn in.
    fileprivate init?(_ drawing: PKDrawing, height: Double) {
        let points = drawing.strokes.map { stroke in
            let places = stroke.path.interpolatedPoints(by: .distance(2)).map(\.location)
            return (places.isEmpty ? stroke.path.map(\.location) : places).map {
                let place = $0.applying(stroke.transform)
                // On a page the points are counted from below.
                return PDFPoint(x: place.x, y: height - place.y)
            }
        }
        self.init(points: points, lineWidth: SignaturePad.lineWidth)
    }
}
