#if DEBUG
import Foundation

/// An invented form for the UI tests, written by hand, because PDFKit cannot create every kind of field.
enum DemoForm {
    private static let page = 3, font = 4, text = 5, boxOff = 6, boxOn = 7, circleOff = 8, circleOn = 9
    private static let firstField = 10
    /// The two round buttons belong to one field, which is the last object.
    private static let buttons = [13, 14], group = 18

    static func data() -> Data {
        var file = "%PDF-1.7\n", places: [Int] = []
        for (index, object) in objects.enumerated() {
            places.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let start = file.utf8.count
        file += "xref\n0 \(places.count + 1)\n0000000000 65535 f \n"
        file += places.map { String(format: "%010d 00000 n \n", $0) }.joined()
        file += "trailer\n<< /Size \(places.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        return Data(file.utf8)
    }

    private static var objects: [String] {
        let onPage = Array(firstField..<group), names = onPage.filter { !buttons.contains($0) } + [group]
        let looks = "/DR << /Font << /Helv \(font) 0 R >> >> /DA (/Helv 12 Tf 0 g)"
        return [
            "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [\(list(names))] \(looks) >> >>",
            "<< /Type /Pages /Kids [\(page) 0 R] /Count 1 >>",
            """
            << /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents \(text) 0 R /Annots [\(list(onPage))] \
            /Resources << /Font << /Helv \(font) 0 R >> >> >>
            """,
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
            stream("", labels),
            look(box), look(box + " 0 0.3 0.7 RG 2 w 3.5 8 m 7 4 l 13 13 l S"),
            look(circle), look(circle + " 0 0.3 0.7 rg " + dot),
        ] + fields + [
            "<< /FT /Btn /Ff 49152 /T (purpose) /TU (Purpose) /V /Off /Kids [\(list(buttons))] >>",
        ]
    }

    private static func list(_ objects: [Int]) -> String { objects.map { "\($0) 0 R" }.joined(separator: " ") }

    // MARK: Fields

    private static var fields: [String] {
        let date = #"/S /JavaScript /JS (AFDate_FormatEx\("dd.mm.yyyy"\);)"#
        let purpose = "/Parent \(group) 0 R /AS /Off"
        return [
            field([200, 698, 535, 722], "/FT /Tx /Ff 2 /T (name) /TU (Name)"),
            field([200, 658, 340, 682], "/FT /Tx /T (born) /TU (Date of birth) /AA << /F << \(date) >> >>"),
            field(
                [200, 618, 340, 642],
                "/FT /Ch /Ff 131072 /T (country) /TU (Country) /Opt [[(TM) (Turkmenistan)] [(KR) (Korea)]] /V (TM)"
            ),
            field([200, 582, 216, 598], purpose + looks("Business", circleOn, circleOff)),
            field([300, 582, 316, 598], purpose + looks("Private", circleOn, circleOff)),
            field([200, 478, 535, 562], "/FT /Tx /Ff 4096 /T (remarks) /TU (Remarks)"),
            field(
                [60, 442, 76, 458], "/FT /Btn /T (agree) /TU (I agree) /V /Off /AS /Off" + looks("Yes", boxOn, boxOff)
            ),
            field([200, 360, 400, 410], "/FT /Sig /T (signature) /TU (Signature)"),
        ]
    }

    private static func field(_ area: [Int], _ entries: String) -> String {
        let rect = area.map(String.init).joined(separator: " ")
        return """
            << /Type /Annot /Subtype /Widget /P \(page) 0 R /F 4 /Rect [\(rect)] /DA (/Helv 12 Tf 0 g) \
            /MK << /BC [0.6 0.6 0.6] /BG [0.95 0.97 1] >> \(entries) >>
            """
    }

    private static func looks(_ name: String, _ on: Int, _ off: Int) -> String {
        " /AP << /N << /\(name) \(on) 0 R /Off \(off) 0 R >> >>"
    }

    // MARK: Drawings

    private static let box = "0.4 G 1 w 0.5 0.5 15 15 re S"
    private static let circle = """
        0.4 G 1 w 15.5 8 m 15.5 12.14 12.14 15.5 8 15.5 c 3.86 15.5 0.5 12.14 0.5 8 c 0.5 3.86 3.86 0.5 8 0.5 c \
        12.14 0.5 15.5 3.86 15.5 8 c S
        """
    private static let dot = """
        12 8 m 12 10.21 10.21 12 8 12 c 5.79 12 4 10.21 4 8 c 4 5.79 5.79 4 8 4 c 10.21 4 12 5.79 12 8 c f
        """

    private static func look(_ drawing: String) -> String {
        stream("/Type /XObject /Subtype /Form /BBox [0 0 16 16]", drawing)
    }

    private static func stream(_ entries: String, _ content: String) -> String {
        "<< \(entries) /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
    }

    private static var labels: String {
        let lines: [(x: Int, y: Int, size: Int, text: String)] = [
            (60, 770, 24, "Application"), (60, 745, 11, "An invented form. It only shows how fields look."),
            (60, 706, 12, "Name"), (60, 666, 12, "Date of birth"), (60, 626, 12, "Country"),
            (60, 586, 12, "Purpose"), (222, 586, 12, "Business"), (322, 586, 12, "Private"),
            (60, 546, 12, "Remarks"), (84, 446, 12, "I agree that this is only an example."),
            (60, 380, 12, "Signature"),
        ]
        return lines.map { "BT /Helv \($0.size) Tf \($0.x) \($0.y) Td (\($0.text)) Tj ET" }.joined(separator: "\n")
    }
}
#endif
