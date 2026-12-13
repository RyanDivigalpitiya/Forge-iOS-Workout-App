import SwiftUI

/// One food in the meal editor. Per macro, top to bottom: the food's amount
/// per serving (grey), the meal's remaining gap, the meal's status chip, and
/// a stepper showing what this food contributes. A stepper moves its macro
/// by one step (10 cal or 1 g) by rescaling the food's amount, so the other
/// three follow.
struct FoodCardView: View {
    @Binding var food: MealFood
    /// The meal's status per macro (index = `MacroKind.rawValue`).
    let mealStatus: [MealTargetsCalculator.Status]
    let onEdit: () -> Void
    let onAmount: () -> Void

    @EnvironmentObject var settings: GlobalSettings
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(food.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(settings.fgColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onAmount) {
                    Text(food.amount.display)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(8)
                        .background(MealStyle.track, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Amount, \(food.amount.display)")
                .accessibilityHint("Change how much of \(food.name) goes in this meal")
                Button(action: onEdit) {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(MealStyle.tertiary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(food.name)")
            }
            Text("Grey values are per \(food.serving.display)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(MacroKind.allCases) { kind in
                    column(kind)
                }
            }
        }
        .mealCard(padding: 14)
    }

    private func column(_ kind: MacroKind) -> some View {
        let status = mealStatus.indices.contains(kind.rawValue) ? mealStatus[kind.rawValue]
                                                                : MealTargetsCalculator.Status(gap: 0, onTarget: true)
        let color = settings.mealStatusColor(status.onTarget)
        let has = food.perServing[kind] > 0
        let value = Int(food.macros[kind].rounded())
        return VStack(spacing: 6) {
            Text(kind.format(food.perServing[kind]))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel("\(kind.format(food.perServing[kind])) per serving")
            MacroGapLabel(kind: kind, gap: status.gap, color: color, size: 13)
            MacroStatusChip(text: kind.chipLabel, color: color, minWidth: 0)
            VStack(spacing: 0) {
                stepButton("plus", enabled: has) { step(kind, 1) }
                Text("\(value)")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(has ? .black : MealStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .overlay(alignment: .top) { divider }
                    .overlay(alignment: .bottom) { divider }
                stepButton("minus", enabled: has && value > 0) { step(kind, -1) }
            }
            .frame(maxWidth: 76)
            .background(has ? color : MealStyle.track,
                         in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(kind.title) from \(food.name)")
            .accessibilityValue(kind == .calories ? "\(value) calories" : "\(value) grams")
            .accessibilityHint(has ? "Adjust to change the amount" : "This food has no \(kind.title.lowercased())")
            .accessibilityAdjustableAction { direction in
                guard has else { return }
                step(kind, direction == .increment ? 1 : -1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle().fill(.black.opacity(0.18)).frame(height: 1).padding(.horizontal, 10)
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            haptic.impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    private func step(_ kind: MacroKind, _ direction: Int) {
        var copy = food
        if copy.step(kind, direction: direction) { food = copy }
    }
}
