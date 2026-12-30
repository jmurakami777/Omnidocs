#if DEBUG
import FormsCore
import Foundation

/// An invented form for the UI tests, with every kind of question and one answer.
enum DemoSurvey {
    static func write(to url: URL) throws {
        let name = FormQuestion(.text, title: "Your name", explanation: "As in your passport", isRequired: true)
        let food = FormQuestion(.choice, title: "Lunch – обед – 점심", options: ["Fish", "Рис", "채식"])
        let form = Form(
            title: "Visitors", explanation: "Five short questions about your visit.",
            questions: [
                name, food, FormQuestion(.rating, title: "How was the meeting?"),
                FormQuestion(.signature, title: "Signature"), FormQuestion(.file, title: "Papers"),
            ]
        )
        var response = FormResponse(date: Date(timeIntervalSince1970: 1_801_787_400))
        response[name.id].text = "A. Visitor"
        response[food.id].options = [food.options[1].id]
        try FormFile(form).adding(response, files: [:]).write(to: url)
    }
}
#endif
