import SwiftUI

/// Colours and sizes shared by the Meal Plans screens (see the design canvas).
enum MealStyle {
    static let card = Color(red: 36/255, green: 36/255, blue: 38/255)
    static let raised = Color(red: 42/255, green: 42/255, blue: 44/255)
    static let track = Color(red: 58/255, green: 58/255, blue: 60/255)
    static let sheet = Color(red: 28/255, green: 28/255, blue: 30/255)
    static let secondary = Color(red: 142/255, green: 142/255, blue: 147/255)
    static let tertiary = Color(red: 99/255, green: 99/255, blue: 102/255)
    static let faint = Color(red: 72/255, green: 72/255, blue: 74/255)
    static let titleGrey = Color(red: 174/255, green: 174/255, blue: 178/255)
    static let labelChip = Color(red: 242/255, green: 242/255, blue: 247/255)
    static let onTargetGreen = Color(red: 107/255, green: 227/255, blue: 143/255)
    static let cardRadius: CGFloat = 18
}

extension GlobalSettings {
    /// On target is green, unless the theme itself is green: then white, so
    /// on and off target never share a colour.
    var mealOnTargetColor: Color { colorTheme == .green ? .white : MealStyle.onTargetGreen }

    /// On target → green (or white); off target → the theme colour.
    func mealStatusColor(_ onTarget: Bool) -> Color { onTarget ? mealOnTargetColor : fgColor }
}

extension View {
    /// A Meal Plans card: equal padding, dark fill, rounded.
    func mealCard(padding: CGFloat = 16, fill: Color = MealStyle.card) -> some View {
        self.padding(padding)
            .background(fill, in: RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
    }
}

/// One of the four macro icons (lightning, chicken, bread, butter).
struct MacroIcon: View {
    let kind: MacroKind
    var size: CGFloat = 28
    var color: Color = .white

    var body: some View {
        Image(kind.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// White column label ("Calories"). Every chip is the size of the
/// "Calories" one, so a row of them lines up.
struct MacroLabelChip: View {
    let text: String

    var body: some View {
        ZStack {
            Text(MacroKind.calories.title).hidden()
            Text(text)
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(.black)
        .lineLimit(1)
        .fixedSize()
        .padding(6)
        .background(MealStyle.labelChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Coloured status chip ("PROT" in green or the theme colour).
struct MacroStatusChip: View {
    let text: String
    let color: Color
    var minWidth: CGFloat = 48
    var fontSize: CGFloat = 12

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .heavy))
            .foregroundStyle(.black)
            .lineLimit(1)
            .fixedSize()
            .padding(6)
            .frame(minWidth: minWidth)
            .background(color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Ryan's checkmark (on target), tinted by the caller's foreground style.
struct CheckIcon: View {
    /// Width; the glyph is 13 × 10.
    var width: CGFloat = 16

    var body: some View {
        Image("IconCheckmark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width * 10 / 13)
            .accessibilityHidden(true)
    }
}

/// Ryan's chevron, pointing up (or down): "these add up into that".
struct ChevronIcon: View {
    var pointsDown = false
    /// Width; the glyph is 36 × 20.
    var width: CGFloat = 18
    var color: Color = .white

    var body: some View {
        Image("IconChevronUp")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width * 20 / 36)
            .rotationEffect(.degrees(pointsDown ? 180 : 0))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// A gap from target: a check when it's exactly met, else "+2g" / "−14".
/// With `saysDirection` the number gets a second line, "over" or "under",
/// and the label keeps that two-line height even for the check, so a row
/// of them lines up.
struct MacroGapLabel: View {
    let kind: MacroKind
    let gap: Int
    let color: Color
    var size: CGFloat = 14
    var saysDirection = false

    var body: some View {
        Group {
            if gap == 0 {
                CheckIcon(width: size * 1.15)
            } else if saysDirection {
                VStack(spacing: 0) {
                    number
                    Text(gap < 0 ? "under" : "over")
                        .font(.system(size: size, weight: .semibold))
                }
            } else {
                number
            }
        }
        .foregroundStyle(color)
        .frame(height: saysDirection ? size * 2.5 : size + 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var number: some View {
        Text(kind.formatSigned(Double(gap)))
            .font(.system(size: size, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var accessibilityText: String {
        guard gap != 0 else { return "On target" }
        let amount = kind == .calories ? "\(abs(gap)) calories" : "\(abs(gap)) grams"
        return "\(amount) \(gap < 0 ? "under" : "over") target"
    }
}

/// A white + over − stepper, for beside a wheel (a food's serving in the
/// meal editor): white, not the theme colour, because on that screen the
/// theme colour means "off target". Holding a half repeats it.
struct VerticalStepper: View {
    let label: String
    var canIncrease = true
    var canDecrease = true
    let onPlus: () -> Void
    let onMinus: () -> Void

    @EnvironmentObject var settings: GlobalSettings
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        VStack(spacing: 0) {
            half("plus", "More \(label)", enabled: canIncrease, action: onPlus)
            Rectangle()
                .fill(.black.opacity(0.18))
                .frame(width: 22, height: 1)
            half("minus", "Less \(label)", enabled: canDecrease, action: onMinus)
        }
        .frame(width: 56)
        .background(.white, in: RoundedRectangle(cornerRadius: settings.cornerRadiusSmall, style: .continuous))
    }

    private func half(_ symbol: String, _ a11y: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            haptic.impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(a11y)
    }
}

/// The split − | + capsule from the exercise editor (85 × 30, theme colour),
/// for steppers that have no wheel above them. Holding a side repeats it.
struct StepperCapsule: View {
    let label: String
    var canDecrease = true
    var canIncrease = true
    var height: CGFloat = 30
    let onMinus: () -> Void
    let onPlus: () -> Void

    @EnvironmentObject var settings: GlobalSettings
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        HStack(spacing: 0) {
            side("minus", "Less \(label)", enabled: canDecrease, action: onMinus)
            Rectangle()
                .frame(width: 1, height: 18)
                .foregroundStyle(.black.opacity(0.3))
            side("plus", "More \(label)", enabled: canIncrease, action: onPlus)
        }
        .frame(height: height)
        .background(settings.fgColor, in: RoundedRectangle(cornerRadius: settings.cornerRadiusSmall, style: .continuous))
    }

    private func side(_ symbol: String, _ a11y: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            haptic.impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .bold()
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(a11y)
    }
}

/// Numbered step badge (1, 2, 3).
struct StepBadge: View {
    let number: Int
    var size: CGFloat = 20

    @EnvironmentObject var settings: GlobalSettings

    var body: some View {
        Text("\(number)")
            .font(.system(size: size * 0.6, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: size, height: size)
            .background(settings.fgColor, in: Circle())
    }
}

/// Title + body + optional button, centred: Meal Plans' empty states.
struct MealEmptyState<Icon: View>: View {
    let title: String
    let message: String
    var buttonTitle: String?
    var buttonSymbol: String = "plus"
    var action: (() -> Void)?
    @ViewBuilder let icon: () -> Icon

    @EnvironmentObject var settings: GlobalSettings

    var body: some View {
        VStack(spacing: 12) {
            icon()
                .padding(.bottom, 4)
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(MealStyle.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if let buttonTitle, let action {
                Button(action: action) {
                    Label(buttonTitle, systemImage: buttonSymbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(14)
                        .background(settings.fgColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// "25 cal less and 50 g more protein" from a mismatch or gap.
func mealDifferenceText(_ diff: Macros) -> String {
    let words: [String] = MacroKind.allCases.compactMap { kind in
        let n = Int(diff[kind].rounded())
        guard n != 0 else { return nil }
        let amount = kind == .calories ? "\(abs(n).formatted()) cal" : "\(abs(n)) g"
        let direction = n < 0 ? "less" : "more"
        return kind == .calories ? "\(amount) \(direction)" : "\(amount) \(direction) \(kind.title.lowercased())"
    }
    guard let last = words.last else { return "" }
    return words.count == 1 ? last : words.dropLast().joined(separator: ", ") + " and " + last
}
