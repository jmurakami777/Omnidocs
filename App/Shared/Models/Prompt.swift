import Observation

/// A question to the user in the middle of some work. The work waits until there is an answer.
@MainActor
@Observable
final class Prompt<Question, Answer: Sendable> {
    private(set) var question: Question?
    @ObservationIgnored private var continuation: CheckedContinuation<Answer?, Never>?

    /// Throws `CancellationError` when the user closes the question without an answer.
    func ask(_ question: Question) async throws -> Answer {
        answer(nil)
        let answer = await withCheckedContinuation { continuation in
            self.continuation = continuation
            self.question = question
        }
        guard let answer else { throw CancellationError() }
        return answer
    }

    func answer(_ answer: Answer?) {
        question = nil
        continuation?.resume(returning: answer)
        continuation = nil
    }
}
