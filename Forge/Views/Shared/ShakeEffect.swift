import SwiftUI

/// A horizontal shake, for "no" (a tap on a control that is locked right
/// now). Drive it with a counter: animate `animatableData` from n to n + 1
/// (linear, ~0.4s) and the view swings `shakes` times, ending where it
/// started.
struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    var amplitude: CGFloat = 10
    var shakes: CGFloat = 3

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            translationX: amplitude * sin(animatableData * .pi * shakes),
            y: 0
        ))
    }
}
