import SwiftUI

struct SetView: View {

    enum Content {
        // Renders one set with its index: "Set 1 • 100 lb × 12 reps"
        case individual(set: Set, index: Int)
        // Renders a count summary: "3 sets × 100 lb × 12 reps"
        case summary(count: Int, firstSet: Set?)
    }

    enum Appearance {
        case standard                               // PlanEditor: solid accent-color label, dark text
        case muted                                  // History: buttonCircleBgColor label, white text
        case workoutActive(isCompleted: Bool)       // Workout: animated strikethrough + dimmed when completed
        case workoutActiveCollab(isCompleted: Bool) // Joint workout: weight/reps rendered as grey label chips so the compressed horizontal budget still fits
    }

    let content: Content
    let appearance: Appearance

    @EnvironmentObject var settings: GlobalSettings
    private let bgColor = GlobalSettings.shared.bgColor
    private let setsFontSize = GlobalSettings.shared.setsFontSize
    private let setsSpacing = GlobalSettings.shared.setsSpacing

    var body: some View {
        let labelText: String
        let labelCount: Int  // for width threshold (number to render)
        let weight: Float?
        let reps: Int?
        let tillFailure: Bool

        switch content {
        case .individual(let set, let index):
            labelText = "Set \(index + 1)"
            labelCount = index + 1
            weight = set.weight
            reps = set.reps
            tillFailure = set.tillFailure
        case .summary(let count, let firstSet):
            labelText = "\(count) set\(count == 1 ? "" : "s")"
            labelCount = count
            weight = firstSet?.weight
            reps = firstSet?.reps
            tillFailure = false
        }

        let isCompleted: Bool = {
            switch appearance {
            case .workoutActive(let c), .workoutActiveCollab(let c): return c
            default: return false
            }
        }()

        let isCollabActive: Bool = {
            if case .workoutActiveCollab = appearance { return true }
            return false
        }()

        let isWorkoutActiveMode: Bool = {
            switch appearance {
            case .workoutActive, .workoutActiveCollab: return true
            default: return false
            }
        }()

        let labelWidth: CGFloat = {
            if isCollabActive {
                return labelCount > 9 ? 54 : 46
            } else {
                return labelCount > 9 ? 67 : 58
            }
        }()

        let labelBg: Color = {
            switch appearance {
            case .standard, .workoutActive, .workoutActiveCollab: return settings.fgColor
            case .muted: return GlobalSettings.shared.buttonCircleBgColor
            }
        }()

        let labelTextColor: Color = {
            switch appearance {
            case .standard, .workoutActive, .workoutActiveCollab: return bgColor
            case .muted: return .white
            }
        }()

        let setLabelFontSize: CGFloat = isCollabActive ? 13 : 16

        // The workout lays its rows out right to left, so each set's
        // checkbox can sit at the card's trailing edge (in reach of the
        // thumb, which matters most on the wide iPhone Duo): reps, weight,
        // then the Set chip, right-justified against the checkbox. The plan
        // editor and history keep the left-to-right row.
        let isMirrored = isWorkoutActiveMode

        let setLabel = Text(labelText)
            .font(.system(size: setLabelFontSize))
            .foregroundColor(labelTextColor)
            .frame(width: labelWidth, height: 28)
            .background(labelBg)
            .cornerRadius(settings.cornerRadiusSmall)
            .padding(isMirrored ? .leading : .trailing, setsSpacing + 2)
            .opacity(isCompleted ? 0.5 : 1)

        return ZStack {
            HStack {
                if isMirrored {
                    // No minimum: the closed Duo's row has only a few points
                    // to spare beside "35 lb × Until Failure".
                    Spacer(minLength: 0)
                    setDetail(weight: weight, reps: reps, tillFailure: tillFailure,
                              isCollabActive: isCollabActive, isCompleted: isCompleted, isMirrored: true)
                    setLabel
                } else {
                    setLabel
                    setDetail(weight: weight, reps: reps, tillFailure: tillFailure,
                              isCollabActive: isCollabActive, isCompleted: isCompleted, isMirrored: false)
                    Spacer()
                }
            }
            .fontWeight(.bold)
            .font(.system(size: setsFontSize))
            .opacity(isCompleted ? 0.3 : 1)

            // Strikethrough overlay — emitted for both workoutActive variants.
            // Conditional values preserve the original animation: width 0→∞,
            // opacity 0→1, offset 20→10 all interpolate together when the
            // parent's withAnimation block toggles `isCompleted`. It grows
            // from the checkbox side (the workout's rows are mirrored, so
            // that is the trailing edge).
            if isWorkoutActiveMode {
                HStack {
                    Spacer()
                    Rectangle()
                        .frame(width: isCompleted ? .infinity : 0, height: 2)
                        .opacity(isCompleted ? 1 : 0)
                }
                .offset(x: isCompleted ? 10 : 20, y: 0)
            }
        }
    }

    /// Weight × reps (or "No sets"). Mirrored, it reads reps × weight so the
    /// weight stays beside the Set chip.
    @ViewBuilder
    private func setDetail(weight: Float?, reps: Int?, tillFailure: Bool,
                           isCollabActive: Bool, isCompleted: Bool, isMirrored: Bool) -> some View {
        if let weight, let reps {
            let weightString = WeightUnit.formatWeight(lbs: Double(weight), in: settings.weightUnit)
            let repsString = tillFailure ? "Until Failure" : "\(reps) rep\(reps == 1 ? "" : "s")"
            if isCollabActive {
                collabChip(isMirrored ? "\(repsString) x \(weightString)" : "\(weightString) x \(repsString)",
                           isCompleted: isCompleted, isMirrored: isMirrored)
            } else {
                let weightText = Text(weightString).foregroundColor(.white)
                let repsText = Text(repsString).foregroundColor(.gray).opacity(0.6)
                let times = Image(systemName: "xmark")
                    .resizable()
                    .frame(width: 10, height: 10)
                    .padding(.top, 3)
                    .foregroundColor(.gray)
                    .opacity(0.6)
                if isMirrored {
                    repsText
                    times.padding(.leading, setsSpacing)
                    weightText.padding(.leading, setsSpacing)
                } else {
                    weightText.padding(.trailing, setsSpacing)
                    times.padding(.trailing, setsSpacing)
                    repsText
                }
            }
        } else {
            Text("No sets")
                .foregroundColor(.gray)
                .opacity(0.6)
        }
    }

    /// Collab-mode weight / reps chip — same shape as the "Set N" label but
    /// smaller font and grey background so two narrow chips fit in the
    /// compressed horizontal budget of a joint-mode set row.
    private func collabChip(_ text: String, isCompleted: Bool, isMirrored: Bool) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(.white)
            .lineLimit(1)
            // Mirrored the weight is on the right: cut from the left so
            // it stays readable ("…Failure x 35 lb").
            .truncationMode(isMirrored ? .head : .tail)
            .frame(height: 28)
            .padding(.horizontal, 8)
            .background(GlobalSettings.shared.buttonCircleBgColor)
            .cornerRadius(settings.cornerRadiusSmall)
            .padding(isMirrored ? .leading : .trailing, setsSpacing)
            .opacity(isCompleted ? 0.5 : 1)
    }
}

struct SetView_Previews: PreviewProvider {
    static var previews: some View {
        let mockSet = Set(weight: 100, reps: 12, tillFailure: false, completed: false)
        VStack(spacing: 20) {
            SetView(content: .individual(set: mockSet, index: 0), appearance: .standard)
            SetView(content: .individual(set: mockSet, index: 0), appearance: .muted)
            SetView(content: .individual(set: mockSet, index: 0), appearance: .workoutActive(isCompleted: false))
            SetView(content: .individual(set: mockSet, index: 0), appearance: .workoutActive(isCompleted: true))
            SetView(content: .summary(count: 3, firstSet: mockSet), appearance: .standard)
        }
        .padding()
        .background(GlobalSettings.shared.bgColor)
        .environmentObject(GlobalSettings.shared)
        .preferredColorScheme(.dark)
    }
}
