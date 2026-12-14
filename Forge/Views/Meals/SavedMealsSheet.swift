import SwiftUI

/// Re-Use a Meal: the saved meals, opened from an empty meal slot. Each
/// card shows the meal's totals against that slot's targets (coloured by
/// the weight goal, like everywhere else). Add plans a copy of it in the
/// slot; Preview opens it in the meal editor to change and Save, or Cancel.
/// Edit reorders and deletes. Meals get here from the meal editor's Save
/// for Re-Use.
///
/// Preview is not presented from here: Meal Plans closes this sheet, opens
/// the editor, and brings the sheet back after. A full-screen cover
/// presented from a sheet lost its navigation bar (Cancel and Save) on the
/// open Duo, where sheets are centred form sheets.
struct SavedMealsSheet: View {

    let slot: Int
    /// The list is empty and the user would rather build a meal.
    var onCreateNew: () -> Void = {}
    /// Preview: Meal Plans opens the saved meal in the meal editor.
    var onPreview: (Meal) -> Void = { _ in }

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var detent: PresentationDetent
    @State private var width: CGFloat = 0
    /// The closed Duo's side column, which this sheet spans: its clock and
    /// status draw over the sheet's right edge, so the content keeps clear of it.
    @State private var sideColumnInset: CGFloat = 0
    @State private var toast: MealToast?

    init(slot: Int, onCreateNew: @escaping () -> Void = {}, onPreview: @escaping (Meal) -> Void = { _ in }) {
        self.slot = slot
        self.onCreateNew = onCreateNew
        self.onPreview = onPreview
        _detent = State(initialValue: .large)
    }

    private var target: Macros { mealPlan.mealTarget(at: slot) ?? .zero }

    var body: some View {
        VStack(spacing: 12) {
            topBar
            Text("For Meal \(slot + 1) \u{00B7} \(MacroKind.calories.format(target.calories)) cal \u{00B7} \(Int(target.protein))g P \u{00B7} \(Int(target.carbs))g C \u{00B7} \(Int(target.fat))g F")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(MealStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if mealPlan.savedMeals.isEmpty {
                MealEmptyState(title: "No saved meals yet",
                               message: "Build a meal, then tap Save for Re-Use in the meal editor. It will wait here for any empty meal.",
                               buttonTitle: "Create New",
                               action: onCreateNew) {
                    HistoryIcon(size: 40)
                        .foregroundStyle(MealStyle.tertiary)
                }
                .frame(maxHeight: .infinity)
            } else if isEditing {
                editList
            } else {
                cards
            }
        }
        // Closed Duo: the content keeps clear of the side column, whose clock
        // and status (and Now Playing above them) reach different depths. 0
        // everywhere else.
        .padding(.trailing, sideColumnInset)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MealStyle.sheet.ignoresSafeArea())
        .mealToast($toast)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .forgeSheetSpansSideColumn()
        // Read outside forgeSheetSpansSideColumn(): inside it the content
        // ignores the side column's inset, so it reads as 0.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { sideColumnInset = $0 }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: mealPlan.savedMeals.isEmpty) { _, empty in
            if empty { isEditing = false }
        }
    }

    // MARK: - chrome

    private var topBar: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.gray)
                    .frame(width: 28, height: 28)
                    .background(GlobalSettings.shared.buttonCircleBgColor, in: Circle())
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .frame(width: 64, alignment: .leading)
            Text("Re-Use a Meal")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(settings.fgColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Button {
                withAnimation { isEditing.toggle() }
            } label: {
                Text(isEditing ? "Done" : "Edit")
                    .font(.system(size: 17, weight: isEditing ? .bold : .semibold))
                    .foregroundStyle(mealPlan.savedMeals.isEmpty ? MealStyle.tertiary : settings.fgColor)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(mealPlan.savedMeals.isEmpty)
            .accessibilityHint(isEditing ? "" : "Reorder or delete saved meals")
            .frame(width: 64, alignment: .trailing)
        }
    }

    // MARK: - cards

    private var cards: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                     count: width >= 560 ? 2 : 1), spacing: 12) {
                ForEach(mealPlan.savedMeals) { meal in
                    card(meal)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
    }

    private func card(_ meal: Meal) -> some View {
        let totals = meal.totals
        let statuses = mealPlan.statuses(total: totals, target: target)
        let fit = MealFitLabel(statuses: statuses)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(meal.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                fit
            }
            Text(foodSummary(meal))
                .font(.system(size: 13))
                .foregroundStyle(MealStyle.secondary)
                .lineLimit(2)
            MacroTotalChips(totals: totals, statuses: statuses)
            HStack(spacing: 10) {
                Button { onPreview(meal) } label: {
                    Label("Preview", systemImage: "eye")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(MealStyle.track, in: Capsule())
                }
                .accessibilityLabel("Preview \(meal.name)")
                .accessibilityHint("Opens it in the meal editor, to change and save")
                Button { add(meal) } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(settings.fgColor, in: Capsule())
                }
                .accessibilityLabel("Add \(meal.name) to meal \(slot + 1)")
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .mealCard(padding: 14, fill: MealStyle.raised)
        .accessibilityElement(children: .contain)
    }

    /// "Rolled Oats, Whey Protein, Peanut Butter and 1 more".
    private func foodSummary(_ meal: Meal) -> String {
        let names = meal.foods.map(\.name)
        let count = "\(names.count) \(names.count == 1 ? "food" : "foods")"
        guard names.count > 3 else { return count + ": " + names.joined(separator: ", ") }
        return count + ": " + names.prefix(3).joined(separator: ", ") + " and \(names.count - 3) more"
    }

    // MARK: - Edit

    private var editList: some View {
        List {
            Text("Drag to reorder. Deleting a saved meal leaves meals already planned alone.")
                .font(.system(size: 13))
                .foregroundStyle(MealStyle.secondary)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            ForEach(mealPlan.savedMeals) { meal in
                // Name over the details, so a long name isn't cut short.
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(settings.fgColor)
                        .lineLimit(2)
                    Text("\(meal.foods.count) \(meal.foods.count == 1 ? "food" : "foods") \u{00B7} \(MacroKind.calories.format(meal.totals.calories)) cal")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MealStyle.secondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 4)
                .listRowBackground(MealStyle.raised)
            }
            .onMove { mealPlan.moveSavedMeals(from: $0, to: $1) }
            .onDelete { mealPlan.deleteSavedMeals(at: $0) }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }

    // MARK: - actions

    private func add(_ meal: Meal) {
        if mealPlan.useSavedMeal(id: meal.id, at: slot) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            toast = MealToast(text: "Meal \(slot + 1) is no longer in your plan, so \u{201C}\(meal.name)\u{201D} can't go there.",
                              symbol: "exclamationmark.circle.fill", isProblem: true)
        }
    }
}
