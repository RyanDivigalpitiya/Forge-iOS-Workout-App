import SwiftUI

/// One meal slot's editor (full-screen cover). Fixed header: the meal's
/// name, its targets over their status chips, and the Meal Total card (the
/// gap per macro, then the total). Below it the food cards scroll, each set
/// by its serving. Cancel discards the draft; Save writes it.
struct MealEditorView: View {

    let slot: Int

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var bodyWeight: BodyWeightViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var draft: Meal
    @State private var isEditingList = false
    @State private var sheet: SheetRoute?
    @State private var targetsActive = false
    @State private var width: CGFloat = 0
    @FocusState private var nameFocused: Bool

    private enum SheetRoute: Identifiable {
        case add
        case editFood(MealFood)

        var id: String {
            switch self {
            case .add: return "add"
            case .editFood(let f): return "edit-\(f.id)"
            }
        }
    }

    init(slot: Int, meal: Meal?) {
        self.slot = slot
        _draft = State(initialValue: meal ?? Meal())
    }

    /// System toolbars (side column, or horizontal on the open Duo) instead
    /// of the drawn footer.
    private var usesSystemBars: Bool { barsAreVertical || horizontalSizeClass == .regular }
    /// Open Duo, wide: header pane beside the food cards.
    private var isSplit: Bool { width >= 760 }
    /// Open Duo, tall: food cards in two columns.
    private var isTwoColumn: Bool { !isSplit && width >= 600 }

    private var target: Macros { mealPlan.mealTarget(at: slot) ?? .zero }
    /// False when Set Meal Targets (opened from this editor) lowered the meal
    /// count below this slot: then saving has nowhere to go, so it's refused
    /// out loud instead of dropped.
    private var slotExists: Bool { slot < (mealPlan.targets?.mealCount ?? 0) }
    private var status: [MealTargetsCalculator.Status] {
        let totals = draft.totals
        return MacroKind.allCases.map { MealTargetsCalculator.status(total: totals[$0], target: target[$0], kind: $0) }
    }

    var body: some View {
        NavigationStack {
            root
                .toolbar { systemToolbar }
                .toolbarVisibility(usesSystemBars ? .automatic : .hidden, for: .navigationBar)
                .toolbarVisibility(usesSystemBars ? .automatic : .hidden, for: .bottomBar)
                .navigationDestination(isPresented: $targetsActive) {
                    SetMealTargetsView()
                }
        }
        .sheet(item: $sheet) { route in
            sheetContent(route)
                .environmentObject(mealPlan)
                .environmentObject(settings)
                .environment(\.colorScheme, .dark)
        }
    }

    // MARK: - layout

    private var root: some View {
        Group {
            if isSplit {
                HStack(spacing: 0) {
                    ScrollView { header }
                        .frame(width: 360)
                    Rectangle().fill(MealStyle.card).frame(width: 1)
                    foods
                        .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    // Its natural height: offered less, the header's labels
                    // shrink (minimumScaleFactor) before the food list gives way.
                    header.fixedSize(horizontal: false, vertical: true)
                    foods
                    if !usesSystemBars { footer }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlobalSettings.shared.bgColor.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var header: some View {
        VStack(spacing: 6) {
            if !slotExists {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(settings.fgColor)
                    Text("Meal \(slot + 1) is no longer in your plan: Set Meal Targets now has \(mealPlan.targets?.mealCount ?? 0) meals. Raise the meal count to save this meal.")
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(settings.fgColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            TextField("", text: $draft.name, prompt: Text("Enter Meal Name").foregroundColor(MealStyle.tertiary))
                .font(.system(size: isSplit ? 28 : 30, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .autocapitalization(.words)
                .submitLabel(.done)
                .focused($nameFocused)
                .accessibilityLabel("Meal \(slot + 1) name")
                .onChange(of: draft.name) { _, newValue in
                    if newValue.count > Validation.maxNameLength {
                        draft.name = String(newValue.prefix(Validation.maxNameLength))
                    }
                }
            HStack(spacing: 8) {
                Color.clear.frame(width: 32, height: 32)
                // The slot number lives here, not in a caption of its own:
                // the header stays put, so every line it spends is a line
                // less for the food cards.
                Text("Meal \(slot + 1) Targets")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(MealStyle.secondary)
                    .frame(maxWidth: .infinity)
                Button {
                    nameFocused = false
                    targetsActive = true
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(MealStyle.tertiary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit meal targets")
            }
            // Each target over its status chip. Inset like the cards' contents
            // (no fill, so the inset is only alignment), so these columns, the
            // Meal Total card's and every food card's line up.
            HStack(alignment: .top, spacing: 8) {
                ForEach(MacroKind.allCases) { kind in
                    let s = status[kind.rawValue]
                    VStack(spacing: 6) {
                        Text(kind.format(target[kind]))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(MealStyle.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        MacroStatusChip(text: kind.chipLabel, color: settings.mealStatusColor(s.onTarget),
                                        minWidth: 50, fontSize: 13)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(kind.title) target \(kind.format(target[kind]))")
                    .accessibilityValue(s.onTarget ? "on target" : "off target")
                }
            }
            .padding(.horizontal, 14)
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(MacroKind.allCases) { kind in
                        let s = status[kind.rawValue]
                        VStack(spacing: 6) {
                            MacroGapLabel(kind: kind, gap: s.gap, color: settings.mealStatusColor(s.onTarget),
                                          size: 14, saysDirection: true)
                            Text(kind.format(draft.totals[kind]))
                                .font(.system(size: 16, weight: .bold))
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
                    Text("Meal Total")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .fixedSize()
                    Rectangle().fill(MealStyle.faint).frame(height: 1)
                }
            }
            .mealCard(padding: 14)
            .padding(.top, 4)
            if !isSplit {
                HStack(spacing: 8) {
                    ForEach(MacroKind.allCases) { _ in
                        ChevronIcon(width: 18)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
            }
        }
        .padding(isTwoColumn ? 24 : 16)
    }

    @ViewBuilder
    private var foods: some View {
        if draft.foods.isEmpty {
            ScrollView {
                MealEmptyState(title: "No food yet",
                               message: "Add a saved food or make a new one. Its macros count toward this meal's targets above.",
                               buttonTitle: usesSystemBars ? "Add Food" : nil,
                               action: usesSystemBars ? { openAddFood() } : nil) {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 38))
                        .foregroundStyle(MealStyle.tertiary)
                }
                .padding(.top, 24)
            }
            .frame(maxHeight: .infinity)
        } else if isEditingList {
            List {
                Text("Drag to reorder. Delete takes the food out of this meal only.")
                    .font(.system(size: 13))
                    .foregroundStyle(MealStyle.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                ForEach(draft.foods) { food in
                    HStack(spacing: 12) {
                        Text(food.name)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(settings.fgColor)
                            .lineLimit(1)
                        Spacer()
                        Text("\(food.amount.display) · \(MacroKind.calories.format(food.macros.calories)) cal")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(MealStyle.secondary)
                            .lineLimit(1)
                    }
                    .listRowBackground(MealStyle.card)
                }
                .onMove { draft.foods.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { draft.foods.remove(atOffsets: $0) }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                                         count: isTwoColumn ? 2 : 1), spacing: 14) {
                    ForEach($draft.foods) { $food in
                        FoodCardView(food: $food, mealStatus: status,
                                     onEdit: { openEdit(food) })
                    }
                }
                .padding(isTwoColumn ? 24 : 16)
                .padding(.bottom, usesSystemBars ? 24 : 0)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    /// The drawn footer on iPhones: Add Food, then Cancel / Save / Edit.
    private var footer: some View {
        VStack(spacing: 0) {
            Button(action: openAddFood) {
                HStack(spacing: 8) {
                    Text("Add Food")
                    Image(systemName: "plus.circle.fill")
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(settings.fgColor)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(MealStyle.track).frame(height: 0.5).padding(.horizontal, 24)
            HStack {
                Button { dismiss() } label: {
                    HStack(spacing: 6) {
                        Text("Cancel")
                        Image(systemName: "xmark.circle.fill")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(settings.fgColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                Button(action: save) {
                    Text("Save")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 92, height: 42)
                        .background(slotExists ? settings.fgColor : MealStyle.tertiary, in: Capsule())
                }
                .disabled(!slotExists)
                .frame(maxWidth: .infinity)
                Button(action: toggleEditing) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down.circle.fill")
                        Text(isEditingList ? "Done" : "Edit")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(draft.foods.isEmpty ? MealStyle.tertiary : settings.fgColor)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .disabled(draft.foods.isEmpty)
            }
            .buttonStyle(.plain)
            .frame(height: 64)
        }
        .background(MealStyle.sheet.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(MealStyle.track).frame(height: 0.5) }
    }

    @ToolbarContentBuilder
    private var systemToolbar: some ToolbarContent {
        if usesSystemBars {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    Label("Cancel", systemImage: "xmark")
                }
                .tint(settings.fgColor)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    Label("Save", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.fgColor)
                .disabled(!slotExists)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button(action: openAddFood) {
                    Label("Add Food", systemImage: "plus")
                }
                .tint(settings.fgColor)
                Button(action: toggleEditing) {
                    Label(isEditingList ? "Done Editing" : "Edit Foods",
                          systemImage: isEditingList ? "checkmark.circle" : "arrow.up.arrow.down")
                }
                .tint(settings.fgColor)
                .disabled(draft.foods.isEmpty)
            }
        }
    }

    // MARK: - sheets

    @ViewBuilder
    private func sheetContent(_ route: SheetRoute) -> some View {
        switch route {
        case .add:
            AddFoodSheet(mode: .add,
                         onAdd: { draft.foods.append($0) },
                         onFoodUpdated: applyLibraryEdit)
        case .editFood(let food):
            AddFoodSheet(mode: .editEntry(food, library: mealPlan.food(id: food.foodId)),
                         onFoodUpdated: applyLibraryEdit,
                         onCopyEdited: { edited in
                             if let i = draft.foods.firstIndex(where: { $0.id == edited.id }) { draft.foods[i] = edited }
                         })
        }
    }

    /// A saved food changed: the draft's copies follow (saved meals already did).
    private func applyLibraryEdit(_ food: Food) {
        for i in draft.foods.indices where draft.foods[i].foodId == food.id {
            draft.foods[i].refresh(from: food)
        }
    }

    // MARK: - actions

    private func openAddFood() {
        nameFocused = false
        sheet = .add
    }

    private func openEdit(_ food: MealFood) {
        nameFocused = false
        sheet = .editFood(food)
    }

    private func toggleEditing() {
        nameFocused = false
        withAnimation { isEditingList.toggle() }
    }

    private func save() {
        guard slotExists else { return }
        nameFocused = false
        mealPlan.saveMeal(draft, at: slot)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
