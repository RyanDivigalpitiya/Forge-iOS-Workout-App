import SwiftUI

/// What the rest pane (iPhone Duo open, wide) and rest band (open, tall)
/// show between rests: how far through the workout you are and the next
/// set — the same "next set" the watch shows between break timers. It keeps
/// the timer's space filled, so nothing appears or vanishes beside the list
/// when a rest starts.
struct UpNextPanel: View {
    /// From `findNextIncompleteSet()`; nil once every set is done.
    let next: (exerciseName: String, setDescription: String)?
    let percentCompleted: Int
    let axis: BreakTimerView.Axis

    @EnvironmentObject var settings: GlobalSettings

    var body: some View {
        if axis == .vertical {
            VStack(spacing: 30) {
                progressRing(diameter: 170)
                details(alignment: .center)
            }
            .padding(24)
        } else {
            HStack(spacing: 28) {
                progressRing(diameter: 150)
                details(alignment: .leading)
                Spacer(minLength: 0)
            }
        }
    }

    private func progressRing(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(Color(.systemGray4), lineWidth: 10)
            Circle()
                .trim(from: 0, to: CGFloat(percentCompleted) / 100)
                .stroke(settings.fgColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: settings.animationStandard), value: percentCompleted)
            VStack(spacing: 0) {
                Text("\(percentCompleted)%")
                    .font(.system(size: 38, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
                Text("Complete")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Color(.systemGray))
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func details(alignment: HorizontalAlignment) -> some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        VStack(alignment: alignment, spacing: 6) {
            if let next {
                Text("Up Next")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(.systemGray))
                Text(next.exerciseName)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(textAlignment)
                let parts = next.setDescription.components(separatedBy: "  →  ")
                if parts.count == 2 {
                    (Text(parts[0]).foregroundColor(settings.fgColor) +
                     Text("  →  \(parts[1])").foregroundColor(Color(.systemGray)))
                        .font(.system(size: 19, weight: .medium))
                } else {
                    Text(next.setDescription)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(Color(.systemGray))
                }
            } else {
                Text("Every set is done")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(textAlignment)
                Text("Tap Done to finish the workout.")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Color(.systemGray))
                    .multilineTextAlignment(textAlignment)
            }
        }
    }
}
