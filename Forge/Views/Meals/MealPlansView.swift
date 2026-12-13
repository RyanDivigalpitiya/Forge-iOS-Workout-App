import SwiftUI

/// Meal Plans home: the day's targets and planned totals, then one card per
/// meal slot. An empty slot offers Re-Use a Meal (the saved meals) and
/// Create New (the meal editor). On the open Duo (wide) the selected meal
/// shows beside the list.
struct MealPlansView: View {

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var bodyWeight: BodyWeightViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical

    @State private var targetsActive = false
    /// The meal editor, for a slot or for a saved meal (Preview). One cover
    /// for both: two `.fullScreenCover`s on one view conflict.
    @State private var editing: EditorRoute?
    /// The slot Re-Use a Meal is open for.
    @State private var reusing: EditingSlot?
    /// Re-Use a Meal's Create New or Preview: the editor opens once that
    /// sheet is gone (presenting it while the sheet is still leaving would
    /// be dropped).
    @State private var afterReuse: EditorRoute?
    /// After a Preview closes, Re-Use a Meal comes back for this slot.
    @State private var reuseAfterEditor: Int?
    @State private var selectedSlot = 0
    @State private var width: CGFloat = 0
    @State private var clearingSlot: Int?

    private struct EditingSlot: Identifiable {
        let slot: Int
        var id: Int { slot }
    }

    private enum EditorRoute: Identifiable {
        /// A meal slot's own meal.
        case slot(Int)
        /// A saved meal (Re-Use a Meal → Preview), against `slot`'s targets.
        case savedMeal(Meal, slot: Int)

        var id: String {
            switch self {
            case .slot(let slot): return "slot-\(slot)"
            case .savedMeal(let meal, _): return "saved-\(meal.id)"
            }
        }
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
                    if mealPlan.meal(at: currentSlot) == nil {
                        ToolbarItem(placement: .bottomBar) {
                            Button { reuse(currentSlot) } label: {
                                Label("Re-Use a Meal", image: "IconHistory")
                            }
                            .tint(settings.fgColor)
                        }
                        ToolbarItem(placement: .bottomBar) {
                            Button { create(currentSlot) } label: {
                                Label("Create New", systemImage: "plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(settings.fgColor)
                        }
                    } else {
                        ToolbarItem(placement: .bottomBar) {
                            Button { editing = .slot(currentSlot) } label: {
                                Label("Edit Meal", systemImage: "pencil")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(settings.fgColor)
                        }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $targetsActive) {
            SetMealTargetsView()
        }
        .fullScreenCover(item: $editing, onDismiss: {
            if let slot = reuseAfterEditor {
                reuseAfterEditor = nil
                reusing = EditingSlot(slot: slot)
            }
        }) { route in
            Group {
                switch route {
                case .slot(let slot):
                    MealEditorView(slot: slot, meal: mealPlan.meal(at: slot))
                case .savedMeal(let meal, let slot):
                    MealEditorView(savedMeal: meal, against: slot)
                }
            }
            .environmentObject(mealPlan)
            .environmentObject(bodyWeight)
            .environmentObject(settings)
            .environment(\.colorScheme, .dark)
        }
        .sheet(item: $reusing, onDismiss: {
            if let next = afterReuse {
                afterReuse = nil
                editing = next
            }
        }) { item in
            SavedMealsSheet(slot: item.slot,
                            onCreateNew: {
                                afterReuse = .slot(item.slot)
                                reusing = nil
                            },
                            onPreview: { meal in
                                afterReuse = .savedMeal(meal, slot: item.slot)
                                reuseAfterEditor = item.slot
                                reusing = nil
                            })
                .environmentObject(mealPlan)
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
            Text("Its foods come out of the plan. Saved foods and saved meals stay.")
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
                LabeledDivider(gap: 14, inset: 12) {
                    Text(anyPlanned ? "Planned so far" : "Nothing planned yet")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(MealStyle.secondary)
                }
                if anyPlanned {
                    let plannedStatus = mealPlan.statuses(total: planned, target: daily.macros)
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(MacroKind.allCases) { kind in
                            let s = plannedStatus[kind.rawValue]
                            VStack(spacing: 2) {
                                Text(kind.format(planned[kind]))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color(white: 0.82))
                                MacroGapLabel(kind: kind, gap: s.gap, color: settings.mealStatusColor(s.meetsGoal), size: 13)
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
            let statuses = mealPlan.statuses(total: totals, target: target)
            let fit = MealFitLabel(statuses: statuses)
            Button { open(slot) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    // "Meal 1 · Oats & Whey" (the name in white), then how it
                    // fits and the chevron (Ryan, 2026-12-13).
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        (Text("Meal \(slot + 1)").foregroundColor(MealStyle.secondary)
                         + Text(meal.name.isEmpty ? "" : " \u{00B7} ").foregroundColor(MealStyle.secondary)
                         + Text(meal.name).foregroundColor(.white))
                            .font(.system(size: 18, weight: .bold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 6) {
                            fit
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(MealStyle.tertiary)
                        }
                        .fixedSize()
                    }
                    // Each column's gap from its target, over its chip.
                    HStack(spacing: 6) {
                        ForEach(MacroKind.allCases) { kind in
                            let status = statuses[kind.rawValue]
                            MacroGapLabel(kind: kind, gap: status.gap,
                                          color: settings.mealStatusColor(status.meetsGoal), size: 13)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    MacroTotalChips(totals: totals, statuses: statuses)
                }
                .padding(14)
                .background(selected ? MealStyle.track : MealStyle.card,
                            in: RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Meal \(slot + 1), \(meal.name.isEmpty ? "untitled" : meal.name), \(fit.text)")
            .contextMenu {
                Button(role: .destructive) { clearingSlot = slot } label: {
                    Label("Clear Meal", systemImage: "trash")
                }
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("MEAL \(slot + 1)")
                        .font(.system(size: 12, weight: .bold))
                        .kerning(0.6)
                        .foregroundStyle(MealStyle.secondary)
                    Text("Nothing planned yet")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(MealStyle.titleGrey)
                        .lineLimit(2)
                        .minimumScaleFactor(0.9)
                    // The two stacked buttons make the card taller: the
                    // target takes two short lines instead of one long one.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Target \(MacroKind.calories.format(target.calories)) cal")
                        Text("\(Int(target.protein))g P \u{00B7} \(Int(target.carbs))g C \u{00B7} \(Int(target.fat))g F")
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(MealStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Meal \(slot + 1), nothing planned. Target \(MacroKind.calories.format(target.calories)) calories")
                Spacer(minLength: 0)
                emptySlotButtons(slot)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? MealStyle.track : Color.clear,
                        in: RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous)
                .strokeBorder(MealStyle.faint, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
            // Beside the buttons, the card itself still opens the editor
            // (on the open Duo it selects the slot). The buttons, being
            // buttons, win their own taps.
            .onTapGesture { open(slot) }
            .accessibilityElement(children: .contain)
        }
    }

    /// Re-Use a Meal over Create New, the same size, at an empty slot's edge.
    private func emptySlotButtons(_ slot: Int) -> some View {
        VStack(spacing: 8) {
            emptySlotButton("Re-Use a Meal", action: { reuse(slot) }) { HistoryIcon(size: 16) }
                .accessibilityLabel("Re-use a saved meal for meal \(slot + 1)")
            emptySlotButton("Create New", action: { create(slot) }) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 16)
            }
            .accessibilityLabel("Create a new meal for meal \(slot + 1)")
        }
        // As wide as the wider of the two; each fills that width.
        .fixedSize(horizontal: true, vertical: false)
    }

    private func emptySlotButton<Icon: View>(_ title: String, action: @escaping () -> Void,
                                             @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon()
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(settings.fgColor)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MealStyle.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func open(_ slot: Int) {
        if showsDetailBeside {
            selectedSlot = slot
        } else {
            editing = .slot(slot)
        }
    }

    /// Create New: the meal editor for an empty slot.
    private func create(_ slot: Int) {
        if showsDetailBeside { selectedSlot = slot }
        editing = .slot(slot)
    }

    /// Re-Use a Meal: the saved meals, to add one to `slot`.
    private func reuse(_ slot: Int) {
        if showsDetailBeside { selectedSlot = slot }
        reusing = EditingSlot(slot: slot)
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
                    let statuses = mealPlan.statuses(total: totals, target: target)
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(MacroKind.allCases) { kind in
                            let s = statuses[kind.rawValue]
                            let color = settings.mealStatusColor(s.meetsGoal)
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
                    if mealPlan.meal(at: slot) == nil {
                        HStack(spacing: 12) {
                            Button { reuse(slot) } label: {
                                HStack(spacing: 8) {
                                    HistoryIcon(size: 18)
                                    Text("Re-Use a Meal")
                                }
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(settings.fgColor)
                                .padding(13)
                                .background(MealStyle.track, in: Capsule())
                            }
                            Button { create(slot) } label: {
                                Label("Create New", systemImage: "plus")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(13)
                                    .background(settings.fgColor, in: Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { editing = .slot(slot) } label: {
                            Label("Edit Meal", systemImage: "pencil")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.black)
                                .padding(13)
                                .background(settings.fgColor, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
        }
    }
}
