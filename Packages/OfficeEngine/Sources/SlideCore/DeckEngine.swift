import OOXMLCore

/// Holds a presentation and goes back when somebody wants to.
public actor DeckEngine {
    /// What the screen shows.
    public struct State: Sendable {
        public let deck: Deck
        public let undoTitle: String?
        public let redoTitle: String?
        /// Goes up with each change.
        public let version: Int
    }

    private struct Step {
        let title: String
        let deck: Deck
        /// Small changes with the same key are taken back together.
        let key: String?
    }

    private static let mostSteps = 100

    private var deck: Deck
    private var past: [Step] = []
    private var future: [Step] = []
    private var version = 0

    public init(_ deck: Deck) { self.deck = deck }

    public var state: State {
        State(deck: deck, undoTitle: past.last?.title, redoTitle: future.last?.title, version: version)
    }

    /// - Parameters:
    ///   - title: for the button that takes the change back.
    ///   - key: while a slider moves, there are many changes, but one step.
    ///   - edit: when it throws, nothing changes.
    @discardableResult
    public func change<Answer: Sendable>(
        _ title: String, key: String? = nil, _ edit: @Sendable (inout Deck) throws -> Answer
    ) throws -> (state: State, answer: Answer) {
        var new = deck
        let answer = try edit(&new)
        if key == nil || past.last?.key != key || !future.isEmpty {
            past.append(Step(title: title, deck: deck, key: key))
            if past.count > Self.mostSteps { past.removeFirst() }
        }
        future = []
        deck = new
        version += 1
        return (state, answer)
    }

    public func undo() -> State {
        guard let step = past.popLast() else { return state }
        future.append(Step(title: step.title, deck: deck, key: nil))
        deck = step.deck
        version += 1
        return state
    }

    public func redo() -> State {
        guard let step = future.popLast() else { return state }
        past.append(Step(title: step.title, deck: deck, key: nil))
        deck = step.deck
        version += 1
        return state
    }
}
