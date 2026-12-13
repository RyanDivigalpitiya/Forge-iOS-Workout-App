import SwiftUI

/// One food in the meal editor: its name and pencil, what it puts into each
/// macro under that macro's status chip (the chip and number take the meal's
/// status colour, so a card shows what it adds to a column that is off), and
/// its serving: an amount wheel with a + / − stepper beside it, and the unit
/// as a menu when the food's unit converts to others. The macros follow the
/// amount. Read-only (`isEditable` false, the meal's View): the serving as
/// text, no pencil, wheel or stepper.
struct FoodCardView: View {
    @Binding var food: MealFood
    /// The meal's status per macro (index = `MacroKind.rawValue`).
    let mealStatus: [MealTargetsCalculator.Status]
    let onEdit: () -> Void
    var isEditable = true

    @EnvironmentObject var settings: GlobalSettings

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(food.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(settings.fgColor)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isEditable {
                    Button(action: onEdit) {
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(MealStyle.tertiary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit \(food.name)")
                }
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(MacroKind.allCases) { kind in
                    column(kind)
                }
            }
            Rectangle().fill(MealStyle.faint).frame(height: 1)
            if isEditable {
                serving
            } else {
                servingText
            }
        }
        .mealCard(padding: 14)
    }

    private func column(_ kind: MacroKind) -> some View {
        let status = mealStatus.indices.contains(kind.rawValue) ? mealStatus[kind.rawValue]
                                                                : MealTargetsCalculator.Status(gap: 0, onTarget: true, meetsGoal: true)
        let color = settings.mealStatusColor(status.meetsGoal)
        return VStack(spacing: 6) {
            MacroStatusChip(text: kind.chipLabel, color: color, minWidth: 50, fontSize: 13)
            Text(kind.format(food.macros[kind]))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title) from \(food.name)")
        .accessibilityValue(kind == .calories ? "\(Int(food.macros[kind].rounded())) calories"
                                              : "\(Int(food.macros[kind].rounded())) grams")
    }

    // MARK: - serving

    /// View: how much of it, as text.
    private var servingText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("SERVING")
                .font(.system(size: 14, weight: .heavy))
                .kerning(0.6)
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(food.amount.display)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Serving, \(food.amount.display)")
    }

    private var options: [Double] { food.amount.unit.wheelOptions(including: food.amount.amount) }
    private var index: Int? { options.firstIndex(of: food.amount.amount) }

    private var serving: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("SERVING")
                    .font(.system(size: 14, weight: .heavy))
                    .kerning(0.6)
                    .foregroundStyle(.white)
                    .fixedSize()
                unitMenu
            }
            Picker("Serving of \(food.name)", selection: $food.amount.amount) {
                ForEach(options, id: \.self) { value in
                    Text(food.amount.unit.displayAmount(value) + " " + food.amount.unit.label(for: value))
                        .foregroundStyle(.white)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .frame(height: 120)
            .clipped()
            VerticalStepper(label: "serving of \(food.name)",
                            canIncrease: (index ?? 0) > 0,
                            canDecrease: (index.map { $0 + 1 < options.count }) ?? false,
                            onPlus: { move(by: -1) },
                            onMinus: { move(by: 1) })
        }
    }

    /// The food's unit; a menu of the units it converts to, when there are any
    /// (a Health Canada food converts across weight, volume and pieces).
    @ViewBuilder
    private var unitMenu: some View {
        let units = food.units
        if units.count > 1 {
            Menu {
                Picker("Unit", selection: Binding(get: { food.amount.unit },
                                                  set: { food.amount = food.amount.converted(to: $0, weights: food.weights) })) {
                    ForEach(units) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(food.amount.unit.rawValue)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(8)
                .background(MealStyle.track, in: Capsule())
            }
            .accessibilityLabel("Unit, \(food.amount.unit.rawValue)")
            .accessibilityHint("Measures \(food.name) in another unit")
        }
    }

    /// Moves the wheel one row: −1 is up the list (more), +1 down (less).
    private func move(by offset: Int) {
        guard let i = index, options.indices.contains(i + offset) else { return }
        food.amount.amount = options[i + offset]
    }
}
