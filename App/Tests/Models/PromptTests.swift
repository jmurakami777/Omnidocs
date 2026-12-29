@testable import OmniDocs
import Testing

@MainActor
struct PromptTests {
    private let prompt = Prompt<String, Int>(pause: .milliseconds(20))

    @Test func waitsForTheAnswer() async throws {
        let work = Task { try await prompt.ask("a") }
        #expect(await eventually { prompt.question == "a" })
        prompt.answer(1)
        #expect(prompt.question == nil)
        #expect(try await work.value == 1)
        prompt.answer(2) // Nobody asked.
        #expect(prompt.question == nil)
    }

    @Test func closingTheQuestionStopsTheWork() async {
        let work = Task { try await prompt.ask("a") }
        #expect(await eventually { prompt.question != nil })
        prompt.answer(nil)
        await #expect(throws: CancellationError.self) { try await work.value }
    }

    /// The second question has to wait until the first one has left the screen.
    @Test func asksOneQuestionAtATime() async throws {
        let first = Task { try await prompt.ask("a") }
        #expect(await eventually { prompt.question == "a" })
        let second = Task { try await prompt.ask("b") }
        await Task.yield()
        prompt.answer(1)
        #expect(prompt.question == nil)
        #expect(await eventually { prompt.question == "b" })
        prompt.answer(2)
        #expect(try await first.value == 1)
        #expect(try await second.value == 2)
    }
}
