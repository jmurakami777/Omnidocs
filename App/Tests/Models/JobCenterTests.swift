import Foundation
@testable import OmniDocs
import Testing

@MainActor
struct JobCenterTests {
    private struct Failure: Error {}

    @Test func returnsTheResultAndDisappears() async throws {
        let center = JobCenter()
        #expect(try await center.run("Copying") { _ in 42 } == 42)
        #expect(center.jobs.isEmpty)
        await #expect(throws: Failure.self) { try await center.run("Copying") { _ in throw Failure() } }
        #expect(center.jobs.isEmpty)
    }

    @Test func showsHowFarItIs() async throws {
        let center = JobCenter(delay: .zero)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        async let result: Void = center.run("Copying") { progress in
            progress(0.25)
            progress(0.5)
            for await _ in gate {}
        }
        #expect(await eventually { center.visibleJobs.first?.fraction == 0.5 })
        #expect(center.visibleJobs.first?.title == "Copying")
        open.finish()
        try await result
        #expect(center.jobs.isEmpty)
    }

    @Test func quickJobsStayInvisible() async throws {
        let center = JobCenter(delay: .seconds(60))
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        async let result: Void = center.run("Copying") { _ in for await _ in gate {} }
        #expect(await eventually { center.jobs.count == 1 })
        #expect(center.visibleJobs.isEmpty)
        open.finish()
        try await result
    }

    @Test func theUserCanStopAJob() async throws {
        let center = JobCenter()
        let work = Task { try await center.run("Copying") { _ in try await Task.sleep(for: .seconds(60)) } }
        #expect(await eventually { !center.jobs.isEmpty })
        center.cancel(try #require(center.jobs.first?.id))
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(center.jobs.isEmpty)
    }
}
