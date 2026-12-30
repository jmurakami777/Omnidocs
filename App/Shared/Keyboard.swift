import SwiftUI
import UIKit

/// Opens and closes the keyboard where SwiftUI's own way does not reach.
@MainActor
enum Keyboard {
    /// A field that leaves the screen inside of a column does not always take the keyboard along.
    static func hide() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// The request to write in a field. Each touch makes a new one, also for the same field.
    struct Wish: Equatable {
        let field: String
        private let start = ContinuousClock.now

        init(field: String) { self.field = field }

        /// A line of a list that scrolls away and comes back shall not open the keyboard again.
        var isFresh: Bool { start.duration(to: .now) < .seconds(10) }
    }
}

extension View {
    /// The text field next to this place opens the keyboard. While a sheet is still coming, iOS forgets such a request
    /// from SwiftUI, and nobody knows how long that takes.
    func opensKeyboard(for wish: Keyboard.Wish?) -> some View { background(KeyboardSeeker(wish: wish)) }
}

private struct KeyboardSeeker: UIViewRepresentable {
    let wish: Keyboard.Wish?

    func makeUIView(context: Context) -> SeekerView { SeekerView() }
    func updateUIView(_ view: SeekerView, context: Context) { view.wish = wish }
    static func dismantleUIView(_ view: SeekerView, coordinator: Void) { view.wish = nil }

    final class SeekerView: UIView {
        private static let pause = Duration.milliseconds(300)
        private static let mostTries = 40
        /// A field that still has the keyboard after this many pauses keeps it.
        private static let proof = 2

        private var search: Task<Void, Never>?

        var wish: Keyboard.Wish? {
            didSet {
                guard wish != oldValue else { return }
                search?.cancel()
                search = nil
                guard let wish, wish.isFresh else { return }
                search = Task { await seek() }
            }
        }

        private func seek() async {
            var held = 0
            for _ in 0..<Self.mostTries where held < Self.proof {
                if let field = nearestField {
                    held = field.isFirstResponder ? held + 1 : 0
                    if !field.isFirstResponder { field.becomeFirstResponder() }
                }
                try? await Task.sleep(for: Self.pause)
                if Task.isCancelled { return }
            }
        }

        /// The first one that shares the smallest part of the screen with this view, but none of another line.
        private var nearestField: UIView? {
            guard window != nil else { return nil }
            var place = superview
            while let current = place {
                if let field = Self.field(in: current) { return field }
                if current is UICollectionViewCell { return nil }
                place = current.superview
            }
            return nil
        }

        private static func field(in view: UIView) -> UIView? {
            if view is UITextField || view is UITextView { return view }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
    }
}
