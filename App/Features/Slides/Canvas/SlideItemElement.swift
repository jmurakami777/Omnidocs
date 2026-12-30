import UIKit

/// A voice reads what lies on the slide.
final class SlideItemElement: UIAccessibilityElement {
    var touch: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        touch?()
        return true
    }
}
