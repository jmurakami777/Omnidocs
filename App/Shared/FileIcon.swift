import StorageCore
import SwiftUI

/// A sheet of paper with a folded corner and a label in the colour of its type, or a folder.
struct FileIcon: View {
    let kind: FileKind
    var label = ""
    var width: CGFloat = 32

    init(_ item: FileItem, width: CGFloat = 32) {
        self.init(kind: item.kind, label: item.typeName, width: width)
    }

    init(kind: FileKind, label: String = "", width: CGFloat = 32) {
        self.kind = kind
        self.label = label
        self.width = width
    }

    var body: some View {
        Group {
            if kind == .folder {
                FolderFigure(width: width)
            } else {
                SheetFigure(color: kind.color, label: label, width: width)
            }
        }
        .frame(width: width, height: width * 1.25)
        .accessibilityHidden(true)
    }
}

private struct SheetFigure: View {
    let color: Color
    let label: String
    let width: CGFloat

    var body: some View {
        let fold = width * 0.3
        ZStack(alignment: .topTrailing) {
            SheetShape(fold: fold)
                .fill(Theme.paper)
                .overlay { SheetShape(fold: fold).stroke(Theme.paperEdge, lineWidth: 1) }
            FoldShape()
                .fill(color.opacity(0.45))
                .frame(width: fold, height: fold)
        }
        .overlay(alignment: .bottomLeading) {
            if !label.isEmpty {
                Text(label.prefix(5))
                    .font(.system(size: width * 0.25, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.paper)
                    .padding(.horizontal, width * 0.09)
                    .padding(.vertical, width * 0.045)
                    .background(color, in: .rect(cornerRadius: width * 0.07))
                    .offset(x: -width * 0.07, y: -width * 0.17)
            }
        }
        .shadow(color: .black.opacity(0.08), radius: width * 0.03, y: width * 0.02)
    }
}

private struct FolderFigure: View {
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            UnevenRoundedRectangle(topLeadingRadius: width * 0.08, topTrailingRadius: width * 0.08)
                .fill(Color.accentColor.opacity(0.7))
                .frame(width: width * 0.42, height: width * 0.2)
                .frame(width: width, height: width * 0.78, alignment: .topLeading)
            RoundedRectangle(cornerRadius: width * 0.08)
                .fill(Color.accentColor.gradient)
                .frame(width: width, height: width * 0.66)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.paper.opacity(0.35))
                        .frame(height: 1)
                        .padding(.horizontal, width * 0.1)
                        .padding(.top, width * 0.12)
                }
        }
    }
}

/// A page whose upper right corner is folded over.
struct SheetShape: Shape {
    let fold: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) * 0.07
        let topLeft = CGPoint(x: rect.minX, y: rect.minY)
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY)
        return Path { path in
            path.move(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
            path.addArc(tangent1End: bottomRight, tangent2End: bottomLeft, radius: radius)
            path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: radius)
            path.addArc(tangent1End: topLeft, tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
            path.closeSubpath()
        }
    }
}

private struct FoldShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

#Preview {
    HStack(spacing: 20) {
        FileIcon(kind: .folder, width: 64)
        FileIcon(kind: .word, label: "DOCX", width: 64)
        FileIcon(kind: .archive, label: "ZIP", width: 64)
        FileIcon(kind: .pdf, label: "PDF", width: 64)
    }
    .padding(40)
    .background(Theme.desk)
}
