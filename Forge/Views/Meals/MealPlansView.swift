import SwiftUI

/// Meal Plans home: the day's targets and planned totals, then one card per
/// meal slot. On the open Duo (wide) the selected meal shows beside the list.
struct MealPlansView: View {

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var bodyWeight: BodyWeightViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical

    @State private var targetsActive = false
    @State private var editing: EditingSlot?
    @State private var selectedSlot = 0
    @State private var width: CGFloat = 0
    @State private var clearingSlot: Int?

    private struct EditingSlot: Identifiable {
        let slot: Int
        var id: Int { slot }
    }

    /// Open Duo, wide: list beside the selected meal.
    private var showsDetailBeside: Bool { width >= 760 }
    /// `selectedSlot`, kept inside the plan when the meal count drops.
    private var currentSlot: Int { min(selectedSlot, max(0, mealPlan.meals.count - 1)) }

    var body: some View {
        Group {
            if mealPlan.targets == nil {
                VStack(spacing: 0) {
                    if let error = mealPlan.loadError { errorBanner(error).padding(16) }
                    MealEmptyState(title: mealPlan.targetsUnreadable ? "Meal targets unavailable" : "Set your targets first",
                                   message: mealPlan.targetsUnreadable
                                       ? "Your saved meal targets couldn't be read, so Meal Plans won't change them or your meals."
                                       : "Forge works out your daily calories and macros from your weight, height and weekly goal, then splits them across your meals.",
                                   buttonTitle: mealPlan.targetsUnreadable ? nil : "Set Meal Targets",
                                   buttonSymbol: "slider.horizontal.3",
                                   action: { targetsActive = true }) {
                        HStack(alignment: .bottom, spacing: 18) {
                            ForEach(MacroKind.allCases) { MacroIcon(kind: $0, size: 34, color: MealStyle.tertiary) }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            } else if showsDetailBeside {
                HStack(spacing: 0) {
                    list
                        .frame(width: 400)
                    Rectangle().fill(MealStyle.card).frame(width: 1)
                    detail
                        .frame(maxWidth: .infinity)
                }
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .toolbar {
            if mealPlan.targets != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { targetsActive = true } label: {
                        Label("Set Meal Targets", systemImage: "slider.horizontal.3")
                            .foregroundColor(settings.fgColor)
                    }
                    .tint(settings.fgColor)
                }
                if barsAreVertical && showsDetailBeside {
                    ToolbarItem(placement: .bottomBar) {
                        Button { editing = EditingSlot(slot: currentSlot) } label: {
                            Label(mealPlan.meal(at: currentSlot) == nil ? "Plan Meal" : "Edit Meal",
                                  systemImage: "pencil")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.fgColor)
                    }
                }
            }
        }
        .navigationDestination(isPresented: $targetsActive) {
            SetMealTargetsView()
        }
        .fullScreenCover(item: $editing) { item in
            MealEditorView(slot: item.slot, meal: mealPlan.meal(at: item.slot))
                .environmentObject(mealPlan)
                .environmentObject(bodyWeight)
                .environmentObject(settings)
                .environment(\.colorScheme, .dark)
        }
        .alert("Clear this meal?", isPresented: Binding(get: { clearingSlot != nil },
                                                       set: { if !$0 { clearingSlot = nil } })) {
            Button("Clear", role: .destructive) {
                if let slot = clearingSlot { mealPlan.clearMeal(at: slot) }
                clearingSlot = nil
            }
            Button("Cancel", role: .cancel) { clearingSlot = nil }
        } message: {
            Text("Its foods come out of the plan. Saved foods stay in History.")
        }
    }

    // MARK: - list

    private var list: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let error = mealPlan.loadError { errorBanner(error) }
                dailyCard
                ForEach(mealPlan.meals.indices, id: \.self) { slot in
                    slotCard(slot)
                }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(settings.fgColor)
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(settings.fgColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var dailyCard: some View {
        if let targets = mealPlan.targets, let daily = mealPlan.daily {
            let planned = mealPlan.dayTotals
            let anyPlanned = mealPlan.meals.contains { $0 != nil }
            VStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Daily Targets")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text(goalSummary(targets))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                }
                HStack(alignment: .top, spacing: 6) {
                    ForEach(MacroKind.allCases) { kind in
                        VStack(spacing: 7) {
                            MacroIcon(kind: kind, size: 26)
                            MacroLabelChip(text: kind.title)
                            Text(kind.format(daily.macros[kind]))
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                HStack(spacing: 8) {
                    Rectangle().fill(MealStyle.faint).frame(height: 1)
                    Text(anyPlanned ? "Planned so far" : "Nothing planned yet")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(MealStyle.secondary)
                        .fixedSize()
                    Rectangle().fill(MealStyle.faint).frame(height: 1)
                }
                if anyPlanned {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(MacroKind.allCases) { kind in
                            let s = MealTargetsCalculator.status(total: planned[kind], target: daily.macros[kind], kind: kind)
                            VStack(spacing: 2) {
                                Text(kind.format(planned[kind]))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color(white: 0.82))
                                MacroGapLabel(kind: kind, gap: s.gap, color: settings.mealStatusColor(s.onTarget), size: 13)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(kind.title) planned")
                        }
                    }
                }
            }
            .mealCard()
        }
    }

    private func goalSummary(_ t: MealTargetsSettings) -> String {
        switch t.goal {
        case .maintain: return "Maintain weight"
        case .gain, .lose:
            let verb = t.goal == .gain ? "Gain" : "Lose"
            if settings.weightUnit == .kg {
                return "\(verb) \(String(format: "%.1f", t.ratePerWeekLbs / MealTargetsCalculator.lbsPerKg)) kg a week"
            }
            let r = (t.ratePerWeekLbs * 100).rounded() / 100
            return "\(verb) \(r == r.rounded() ? String(Int(r)) : String(r)) lb a week"
        }
    }

    @ViewBuilder
    private func slotCard(_ slot: Int) -> some View {
        let target = mealPlan.mealTarget(at: slot) ?? .zero
        let selected = showsDetailBeside && currentSlot == slot
        if let meal = mealPlan.meal(at: slot) {
            let totals = meal.totals
            let statuses = MacroKind.allCases.map { MealTargetsCalculator.status(total: totals[$0], target: target[$0], kind: $0) }
            let off = statuses.filter { !$0.onTarget }.count
            Button { open(slot) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("MEAL \(slot + 1)")
                            .font(.system(size: 12, weight: .bold))
                            .kerning(0.6)
                            .foregroundStyle(MealStyle.secondary)
                        Spacer()
                        HStack(spacing: 4) {
                            if off == 0 { Image(systemName: "checkmark") }
                            Text(off == 0 ? "On target" : "\(off) off target")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(settings.mealStatusColor(off == 0))
                    }
                    HStack {
                        Text(meal.name.isEmpty ? "Meal \(slot + 1)" : meal.name)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(MealStyle.tertiary)
                    }
                    HStack(spacing: 6) {
                        ForEach(MacroKind.allCases) { kind in
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(kind.chipLabel).font(.system(size: 10, weight: .heavy))
                                Text("\(Int(totals[kind].rounded()))").font(.system(size: 14, weight: .heavy))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .foregroundStyle(.black)
                            .padding(6)
                            .frame(maxWidth: .infinity)
                            .background(settings.mealStatusColor(statuses[kind.rawValue].onTarget),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
                .padding(14)
                .background(selected ? MealStyle.track : MealStyle.card,
                            in: RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Meal \(slot + 1), \(meal.name.isEmpty ? "untitled" : meal.name), \(off == 0 ? "on target" : "\(off) off target")")
            .contextMenu {
                Button(role: .destructive) { clearingSlot = slot } label: {
                    Label("Clear Meal", systemImage: "trash")
                }
            }
        } else {
            Button { open(slot) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("MEAL \(slot + 1)")
                        .font(.system(size: 12, weight: .bold))
                        .kerning(0.6)
                        .foregroundStyle(MealStyle.secondary)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Nothing planned yet")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(MealStyle.titleGrey)
                            Text("Target \(MacroKind.calories.format(target.calories)) cal · \(Int(target.protein))g P · \(Int(target.carbs))g C · \(Int(target.fat))g F")
                                .font(.system(size: 13))
                                .foregroundStyle(MealStyle.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(settings.fgColor)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? MealStyle.track : Color.clear,
                            in: RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous)
                    .strokeBorder(MealStyle.faint, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Meal \(slot + 1), nothing planned. Plan this meal")
        }
    }

    private func open(_ slot: Int) {
        if showsDetailBeside {
            selectedSlot = slot
        } else {
            editing = EditingSlot(slot: slot)
        }
    }

    // MARK: - detail (open Duo, wide)

    @ViewBuilder
    private var detail: some View {
        let slot = currentSlot
        let target = mealPlan.mealTarget(at: slot) ?? .zero
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MEAL \(slot + 1) OF \(mealPlan.meals.count)")
                        .font(.system(size: 12, weight: .bold))
                        .kerning(0.6)
                        .foregroundStyle(MealStyle.secondary)
                    Text(mealPlan.meal(at: slot).map { $0.name.isEmpty ? "Meal \(slot + 1)" : $0.name } ?? "Nothing planned yet")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                }
                if let meal = mealPlan.meal(at: slot) {
                    let totals = meal.totals
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(MacroKind.allCases) { kind in
                            let s = MealTargetsCalculator.status(total: totals[kind], target: target[kind], kind: kind)
                            let color = settings.mealStatusColor(s.onTarget)
                            VStack(spacing: 6) {
                                Text("of \(kind.format(target[kind]))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(MealStyle.secondary)
                                Text(kind.format(totals[kind]))
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(color)
                                MacroStatusChip(text: kind.chipLabel, color: color, minWidth: 50)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .mealCard()
                    VStack(spacing: 0) {
                        ForEach(meal.foods) { food in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(food.name)
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(settings.fgColor)
                                    Spacer()
                                    Text(food.amount.display)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(MealStyle.secondary)
                                }
                                Text(MacroKind.allCases.map { kind in
                                    kind == .calories ? "\(kind.format(food.macros[kind])) cal"
                                                      : "\(kind.format(food.macros[kind])) \(kind.title.lowercased())"
                                }.joined(separator: " · "))
                                    .font(.system(size: 14))
                                    .foregroundStyle(MealStyle.titleGrey)
                            }
                            .padding(14)
                            .overlay(alignment: .bottom) { Rectangle().fill(MealStyle.track).frame(height: 0.5) }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } else {
                    Text("Target \(MacroKind.calories.format(target.calories)) cal · \(Int(target.protein))g protein · \(Int(target.carbs))g carbs · \(Int(target.fat))g fat")
                        .font(.system(size: 15))
                        .foregroundStyle(MealStyle.secondary)
                }
                if !barsAreVertical {
                    Button { editing = EditingSlot(slot: slot) } label: {
                        Label(mealPlan.meal(at: slot) == nil ? "Plan Meal" : "Edit Meal", systemImage: "pencil")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(13)
                            .background(settings.fgColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
    }
}
