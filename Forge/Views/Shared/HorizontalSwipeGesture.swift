import SwiftUI
import UIKit

/// A sideways pan for views inside a vertical ScrollView (Meal Plans' meal
/// cards: swipe left for View / Edit, right for Delete).
///
/// A SwiftUI `DragGesture` there lost to the scroll view: its pan took the
/// touch and the drag never ended. This UIKit pan only begins when the
/// movement is mostly sideways, so a vertical drag that starts on a card
/// still scrolls the list, and it runs alongside the scroll view's pan.
/// iOS 26's swipe back from anywhere waits for it (see the delegate).
struct HorizontalSwipeGesture: UIGestureRecognizerRepresentable {
    /// The finger's sideways travel since the swipe began.
    var onChanged: (CGFloat) -> Void
    /// Travel and sideways velocity (points per second) at the end; a
    /// cancelled swipe ends with no velocity.
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let travel = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onChanged(travel)
        case .ended:
            onEnded(travel, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed:
            onEnded(travel, 0)
        default:
            break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Only a mostly sideways movement starts the swipe.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }

        /// Alongside the scroll view's pan, which then has nothing to scroll.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }

        /// iOS 26's swipe back from anywhere in the content is a plain pan
        /// too: it waits for this one, or a right swipe on a card would leave
        /// the screen instead of showing Delete. The edge swipe back
        /// (`UIScreenEdgePanGestureRecognizer`) is left alone.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
                && !(other is UIScreenEdgePanGestureRecognizer)
                && !(other.view is UIScrollView)
        }
    }
}
