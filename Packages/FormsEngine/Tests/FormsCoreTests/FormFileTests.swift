import Foundation
import OOXMLCore
import SheetCore
import Testing
@testable import FormsCore

struct FormFileTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let form = Form(title: "Sorag: Опрос / 설문", explanation: "Bir mysal", questions: [
        FormQuestion(.text, title: "Adyňyz – Имя – 이름", isRequired: true),
        FormQuestion(.choice, title: "Iýmit", options: ["Et", "Рыба", "채식"]),
        FormQuestion(.rating, title: "Rating"), FormQuestion(.signature, title: "Gol"),
        FormQuestion(.file, title: "Resminamalar"),
    ])

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func url(_ name: String) -> URL { folder.appendingPathComponent(name) }
    private func clean() { try? FileManager.default.removeItem(at: folder) }

    private func response(_ name: String, seconds: Double = 0) -> (FormResponse, [UUID: Data]) {
        let picture = FormAttachment(name: "Gol.png", size: 3), text = FormAttachment(name: "Çözgüt.txt", size: 2)
        var response = FormResponse(date: Date(timeIntervalSince1970: 1_801_787_400.7 + seconds))
        let ids = form.questions.map(\.id)
        response[ids[0]].text = name
        response[ids[1]].options = [form.questions[1].options[0].id, form.questions[1].options[2].id]
        response[ids[1]].text = "Balyk"
        response[ids[2]].rating = 4
        response[ids[3]].files = [picture]
        response[ids[4]].files = [text]
        return (response, [picture.id: Data([1, 2, 3]), text.id: Data([4, 5])])
    }

    @Test func keepsEverything() throws {
        defer { clean() }
        let (first, files) = response("Öwezow"), (second, _) = response("홍길동", seconds: 60)
        var others = second
        for question in form.questions.suffix(2) { others[question.id].files = [] }
        let written = try FormFile(form).adding(others, files: [:]).adding(first, files: files)
            .write(to: url("Sorag.omniform"))
        let file = try FormFile(url("Sorag.omniform"))
        #expect(file.form == form)
        // The oldest one first.
        #expect(file.responses.map { $0[form.questions[0].id].text } == ["Öwezow", "홍길동"])
        #expect(file.responses.map(\.answers) == [first.answers, others.answers])
        #expect(Set(written.responses.map(\.id)) == Set(file.responses.map(\.id)))
        #expect(written.responses.last == file.responses.first)
        for attachment in file.responses[0].files {
            #expect(try file.data(of: attachment) == files[attachment.id])
            #expect(try written.data(of: attachment) == files[attachment.id])
        }
        #expect(file.hasAnswers(to: form.questions[2].id) && !file.hasAnswers(to: UUID()))
        #expect(file.hasAnswers(with: form.questions[1].options[0].id))
        #expect(!file.hasAnswers(with: form.questions[1].options[1].id))
    }

    /// Otherwise a form with many pictures would be written anew with every answer.
    @Test func addsAnswersAtTheEnd() throws {
        defer { clean() }
        let (first, files) = response("One"), (second, more) = response("Two", seconds: 5)
        try FormFile(form).adding(first, files: files).write(to: url("1")).adding(second, files: more)
            .write(to: url("2"))
        let start = try Data(contentsOf: url("1")), end = try #require(start.range(of: Data("PK\u{1}\u{2}".utf8)))
        #expect(try Data(contentsOf: url("2")).starts(with: start[..<end.lowerBound]))
        #expect(try FormFile(url("2")).responses.count == 2)
    }

    @Test func removesAnswersWithTheirFiles() throws {
        defer { clean() }
        let (first, files) = response("One"), (second, more) = response("Two", seconds: 5)
        let file = try FormFile(form).adding(first, files: files).adding(second, files: more).write(to: url("1"))
        try file.removing([first.id]).write(to: url("2"))
        let again = try FormFile(url("2"))
        #expect(again.responses.map(\.id) == [second.id])
        #expect(try OfficePackage(url("2")).names.count == 4)
        #expect(throws: FormError.missingFile("Gol.png")) { try again.data(of: first.files[0]) }
    }

    @Test func changesTheQuestions() throws {
        defer { clean() }
        var form = form
        form.remove(form.questions[1].id, keepsAnswers: true)
        form.title = "Täze"
        try FormFile(self.form).write(to: url("1")).with(form).write(to: url("2"))
        #expect(try FormFile(url("2")).form == form)
    }

    @Test func refusesWhatItCannotKeep() throws {
        defer { clean() }
        let (response, files) = response("One")
        #expect(throws: FormError.missingFile("Gol.png")) { try FormFile(form).adding(response, files: [:]) }
        var large = files
        large[response.files[0].id] = Data(count: Form.largestFile + 1)
        #expect(throws: FormError.fileTooLarge("Gol.png")) { try FormFile(form).adding(response, files: large) }
        for error in [FormError.tooNew, .damaged, .fileTooLarge("a"), .tooManyAnswers, .missingFile("a")] {
            #expect(error.errorDescription?.isEmpty == false)
        }
    }

    // MARK: Files of other people

    private func file(_ json: String, answer: String? = nil, name: String = "x") throws -> URL {
        var package = OfficePackage()
        package.set(Data(json.utf8), for: PartName("/form.json"), type: "application/json")
        if let answer {
            package.set(Data(answer.utf8), for: PartName("/answers/\(name).json"), type: "application/json")
        }
        let url = url(UUID().uuidString)
        try package.write(to: url)
        return url
    }

    private func json(_ change: (String) -> String = { $0 }) throws -> String {
        change(String(decoding: try JSONEncoder().encode(form), as: UTF8.self))
    }

    @Test func refusesDamagedForms() throws {
        defer { clean() }
        #expect(try FormFile(file(json())).form == form)
        #expect(throws: FormError.tooNew) { try FormFile(file("{\"version\": 2, \"new\": true}")) }
        #expect(throws: FormError.damaged) { try FormFile(file("[]")) }
        #expect(throws: FormError.damaged) {
            try FormFile(file(json { $0.replacing("\"steps\":5", with: "\"steps\":1000000") }))
        }
        let ids = form.questions.map(\.id.uuidString)
        #expect(throws: FormError.damaged) { try FormFile(file(json { $0.replacing(ids[0], with: ids[1]) })) }
        #expect(throws: FormError.damaged) { try FormFile(file(json(), answer: "{}")) }
        let answer = "{\"id\": \"\(ids[0])\", \"date\": \"2027-02-05T00:30:00Z\", \"answers\": []}"
        #expect(throws: FormError.damaged) { try FormFile(file(json(), answer: answer)) }
        #expect(try FormFile(file(json(), answer: answer, name: ids[0])).responses.count == 1)
        #expect(throws: OfficeError.otherFormat) {
            let other = url("other")
            try OfficePackage().write(to: other)
            _ = try FormFile(other)
        }
    }

    // MARK: Export

    @Test func makesATable() throws {
        defer { clean() }
        let (first, files) = response("Öwezow Çary"), (second, more) = response("=1+1", seconds: 3_600)
        var form = form, last = FormResponse(date: Date(timeIntervalSince1970: 1_801_800_000))
        last[form.questions[0].id].text = "Щукина Ёлка\n홍길동"
        let choice = form.questions[1].id
        form.remove(choice, keepsAnswers: true)
        form.change(form.questions[1].id) { $0.title = " " }
        let file = try FormFile(form).adding(first, files: files).adding(second, files: more).adding(last, files: [:])
        let export = FormExport(file.form, file.responses)
        #expect(export.table.columns.map(\.title) == [
            "No.", "Sent", "Adyňyz – Имя – 이름", "Question 2", "Gol", "Resminamalar", "Iýmit (removed question)",
        ])
        #expect(export.table.rows[0] == [
            .number(1), .date(file.responses[0].date), .text("Öwezow Çary"), .number(4), .text("1-3-1 Gol.png"),
            .text("1-4-1 Çözgüt.txt"), .text("Et; 채식; Balyk"),
        ])
        #expect(export.table.rows[2].dropFirst(3).allSatisfy { $0 == .empty })
        #expect(export.files.map(\.name) == [
            "1-3-1 Gol.png", "1-4-1 Çözgüt.txt", "2-3-1 Gol.png", "2-4-1 Çözgüt.txt",
        ])
        let zone = TimeZone(identifier: "Asia/Seoul") ?? .gmt, target = url("Sorag.xlsx")
        try TableWriter(zone: zone).write([export.table], to: target)
        if let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"].map({ URL(fileURLWithPath: $0) }) {
            try? FileManager.default.copyItem(at: target, to: place.appendingPathComponent("form-answers.xlsx"))
            try? CSVWriter(guardsAgainstFormulas: true, zone: zone).data(export.table)
                .write(to: place.appendingPathComponent("form-answers.csv"))
        }
    }

    @Test func putsAnswersIntoWords() {
        let response = response("Öwezow").0
        #expect(form.questions.map { $0.words(of: response[$0.id]) } == [
            "Öwezow", "Et; 채식; Balyk", "4 of 5", "", "",
        ])
        #expect(form.questions[2].words(of: FormAnswer(UUID())).isEmpty)
    }

    @Test func namesOfFilesStayInTheFolder() {
        let question = FormQuestion(.file, title: "File")
        var response = FormResponse()
        response[question.id].files = [FormAttachment(name: "../../a\\b:c\u{0}.txt", size: 1)]
        let export = FormExport(Form(questions: [question]), [response])
        #expect(export.files.map(\.name) == ["1-1-1 ..-..-a-b-c-.txt"])
        let long = FormExport.harmless(String(repeating: "한", count: 300) + ".docx")
        #expect(long == String(repeating: "한", count: 50) + ".docx")
        #expect(FormExport.harmless("a" + String(repeating: ".", count: 400)).count == 150)
        for name in ["", ".", "..", " . "] { #expect(FormExport.harmless(name) == "File") }
        // A removed question that nobody has answered is of no interest.
        var form = Form(questions: [question])
        form.remove(question.id, keepsAnswers: true)
        #expect(FormExport(form, []).table.columns.count == 2)
    }
}
