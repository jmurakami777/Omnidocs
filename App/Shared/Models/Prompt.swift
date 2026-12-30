import Observation

/// Questions to the user in the middle of some work, one at a time. The work waits for the answer.
@MainActor
@Observable
final class Prompt<Question: Sendable, Answer: Sendable> {
    private struct Waiting {
        let question: Question
        let continuation: CheckedContinuation<Answer?, Never>
    }

    private(set) var question: Question?
    @ObservationIgnored private var waiting: [Waiting] = []
    private let pause: Duration

    /// - Parameter pause: while a question leaves the screen, iOS shows nothing new.
    init(pause: Duration = .milliseconds(600)) {
        self.pause = pause
    }

    /// Throws `CancellationError` when the user closes the question without an answer.
    func ask(_ question: Question) async throws -> Answer {
        let answer = await withCheckedContinuation { continuation in
            waiting.append(Waiting(question: question, continuation: continuation))
            if waiting.count == 1 { self.question = question }
        }
        try? await Task.sleep(for: pause)
        waiting.removeFirst()
        self.question = waiting.first?.question
        guard let answer else { throw CancellationError() }
        return answer
    }

    /// Nil when the user does not want to answer.
    func answer(_ answer: Answer?) {
        guard question != nil else { return }
        question = nil
        waiting.first?.continuation.resume(returning: answer)
    }
}
