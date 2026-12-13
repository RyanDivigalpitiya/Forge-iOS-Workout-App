import SwiftUI

/// A meal's editor (full-screen cover): a meal slot's, or a saved meal's
/// (Re-Use a Meal → Preview), shown against a slot's targets. Fixed header:
/// the meal's name, its targets over their status chips, and the Meal Total
/// card (the gap per macro, then the total). Below it the food cards
/// scroll, each set by its serving. Save writes the draft; Cancel throws it
/// away, asking first when something changed. In a slot, Save for Re-Use
/// also keeps a copy in the saved meals.
///
/// A planned meal can open in View (Meal Plans → a meal → View, Ryan
/// 2026-12-13): read-only, each food's serving and macros only, with Close
/// and Edit. Edit switches to the editor; Save and Cancel then come back to
/// View instead of closing.
struct MealEditorView: View {

    /// The slot whose targets the meal is measured against (and, editing a
    /// slot, where Save puts it).
    let slot: Int
    /// True editing a saved meal (Preview): Save updates the saved meal.
    let editsSavedMeal: Bool
    /// Opened in View: Save and Cancel return there rather than closing.
    let opensInView: Bool

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var bodyWeight: BodyWeightViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.forgeBarsAreVertical) private var barsAreVertical
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var draft: Meal
    /// The meal as it stood when editing began; Cancel asks before leaving
    /// a draft that differs from it.
    @State private var original: Meal
    @State private var isViewing: Bool
    @State private var showDiscard = false
    @State private var isEditingList = false
    @State private var sheet: SheetRoute?
    @State private var targetsActive = false
    @State private var width: CGFloat = 0
    @State private var toast: MealToast?
    /// A saved meal that already holds something else, while the user picks
    /// Replace or Save as New.
    @State private var conflict: Meal?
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

    /// Meal slot `slot` (nil meal: nothing planned there yet), in View when
    /// `startsInView` and there is a meal to view, else in the editor.
    init(slot: Int, meal: Meal?, startsInView: Bool = false) {
        self.slot = slot
        self.editsSavedMeal = false
        let viewing = startsInView && meal != nil
        self.opensInView = viewing
        _draft = State(initialValue: meal ?? Meal())
        _original = State(initialValue: meal ?? Meal())
        _isViewing = State(initialValue: viewing)
    }

    /// Previewing (and editing) a saved meal against slot `slot`'s targets.
    init(savedMeal: Meal, against slot: Int) {
        self.slot = slot
        self.editsSavedMeal = true
        self.opensInView = false
        _draft = State(initialValue: savedMeal)
        _original = State(initialValue: savedMeal)
        _isViewing = State(initialValue: false)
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
    /// Save is refused only for a slot that is gone; a saved meal saves anywhere.
    private var canSave: Bool { editsSavedMeal || slotExists }
    private var status: [MealTargetsCalculator.Status] {
        mealPlan.statuses(total: draft.totals, target: target)
    }
    /// The header's chevrons ("these cards add up into that"), when the food
    /// cards are below the header rather than beside it.
    private var showsChevrons: Bool { !isSplit }
    /// The header's and the food list's padding.
    private var edge: CGFloat { isTwoColumn ? 24 : 16 }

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
        .confirmationDialog(conflict.map { "\u{201C}\($0.name)\u{201D} is already saved" } ?? "",
                            isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } }),
                            titleVisibility: .visible,
                            presenting: conflict) { existing in
            Button("Replace \u{201C}\(existing.name)\u{201D}") { replaceSavedMeal(existing) }
            Button("Save as New Meal") { saveAsNewSavedMeal() }
            Button("Cancel", role: .cancel) { conflict = nil }
        } message: { _ in
            Text("The saved one has different foods or amounts. Replace it with this meal, or keep both?")
        }
        .alert("Discard changes?", isPresented: $showDiscard) {
            Button("Discard Changes", role: .destructive) { discardChanges() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text(opensInView ? "The meal goes back to how it was." : "Nothing you changed here will be saved.")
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
                        .mealToast($toast)
                }
            } else {
                VStack(spacing: 0) {
                    // Its natural height: offered less, the header's labels
                    // shrink (minimumScaleFactor) before the food list gives way.
                    header.fixedSize(horizontal: false, vertical: true)
                    // The toast rides over the bottom of the list, just above
                    // the footer or bottom bar its button lives in.
                    foods
                        .frame(maxHeight: .infinity)
                        .mealToast($toast)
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
            if !slotExists && !editsSavedMeal {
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
            if isViewing {
                Text(draft.name.isEmpty ? "Meal \(slot + 1)" : draft.name)
                    .font(.system(size: isSplit ? 28 : 30, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
            } else {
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
            }
            HStack(spacing: 8) {
                Color.clear.frame(width: 32, height: 32)
                // The slot number lives here, not in a caption of its own:
                // the header stays put, so every line it spends is a line
                // less for the food cards.
                Text(editsSavedMeal ? "Saved Meal \u{00B7} Meal \(slot + 1) Targets" : "Meal \(slot + 1) Targets")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(MealStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                if editsSavedMeal || isViewing {
                    // Previewing a saved meal is about the meal, and View
                    // changes nothing; the day's targets would be a detour.
                    Color.clear.frame(width: 32, height: 32)
                } else {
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
                        MacroStatusChip(text: kind.chipLabel, color: settings.mealStatusColor(s.meetsGoal),
                                        minWidth: 50, fontSize: 13)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(kind.title) target \(kind.format(target[kind]))")
                    .accessibilityValue(s.onTarget ? "on target" : (s.meetsGoal ? "past target, fine for your goal" : "off target"))
                }
            }
            .padding(.horizontal, 14)
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(MacroKind.allCases) { kind in
                        let s = status[kind.rawValue]
                        VStack(spacing: 6) {
                            MacroGapLabel(kind: kind, gap: s.gap, color: settings.mealStatusColor(s.meetsGoal),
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
                LabeledDivider(gap: 14, inset: 12) {
                    Text("Meal Total")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .mealCard(padding: 14)
            .padding(.top, 4)
            if showsChevrons {
                HStack(spacing: 8) {
                    ForEach(MacroKind.allCases) { _ in
                        ChevronIcon(width: 18)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 14)
                // Centred between the Meal Total card and the first food card:
                // above, the stack's 6 + this; below, the header's 4 + the
                // list's own `edge` of padding.
                .padding(.top, edge - 2)
            }
        }
        .padding(.horizontal, edge)
        .padding(.top, edge)
        // Deliberately short under the chevrons (see above); `edge` otherwise.
        .padding(.bottom, showsChevrons ? 4 : edge)
    }

    @ViewBuilder
    private var foods: some View {
        if draft.foods.isEmpty {
            ScrollView {
                MealEmptyState(title: "No food yet",
                               message: isViewing ? "Tap Edit to add food to this meal."
                                                  : "Add a saved food or make a new one. Its macros count toward this meal's targets above.",
                               buttonTitle: usesSystemBars && !isViewing ? "Add Food" : nil,
                               action: usesSystemBars && !isViewing ? { openAddFood() } : nil) {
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
                                     onEdit: { openEdit(food) }, isEditable: !isViewing)
                            // Hold to remove, as Meal Plans holds to clear a
                            // meal (Ryan, 2026-12-13). No alert: this is the
                            // draft, and Cancel brings it back. Not in View.
                            .contentShape(.contextMenuPreview,
                                          RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
                            .contextMenu {
                                if !isViewing {
                                    Button(role: .destructive) { remove(food) } label: {
                                        Label("Remove from Meal", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
                .padding(edge)
                .padding(.bottom, usesSystemBars ? 24 : 0)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    /// The drawn footer on iPhones: in View, Close and Edit; editing, Add
    /// Food and Save for Re-Use, then Cancel / Save / Edit.
    @ViewBuilder
    private var footer: some View {
        if isViewing {
            viewFooter
        } else {
            editFooter
        }
    }

    private var viewFooter: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Text("Close")
                    Image(systemName: "xmark.circle.fill")
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(settings.fgColor)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            Button(action: startEditing) {
                Label("Edit", systemImage: "pencil")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 92, height: 42)
                    .background(settings.fgColor, in: Capsule())
            }
            .frame(maxWidth: .infinity)
            // Keeps Edit centred, as Save is in the editor's footer.
            Color.clear.frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .frame(height: 64)
        .background(MealStyle.sheet.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(MealStyle.track).frame(height: 0.5) }
    }

    private var editFooter: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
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
                if !editsSavedMeal {
                    Rectangle().fill(MealStyle.track).frame(width: 0.5, height: 24)
                    Button(action: saveForReuse) {
                        HStack(spacing: 8) {
                            Text("Save for Re-Use")
                            Image(systemName: "square.and.arrow.down")
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Keeps a copy of this meal to re-use in any empty meal")
                }
            }
            .buttonStyle(.plain)
            Rectangle().fill(MealStyle.track).frame(height: 0.5).padding(.horizontal, 24)
            HStack {
                Button(action: attemptCancel) {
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
                        .background(canSave ? settings.fgColor : MealStyle.tertiary, in: Capsule())
                }
                .disabled(!canSave)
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
        if usesSystemBars && isViewing {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    Label("Close", systemImage: "xmark")
                }
                .tint(settings.fgColor)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: startEditing) {
                    Label("Edit", systemImage: "pencil")
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.fgColor)
            }
        } else if usesSystemBars {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: attemptCancel) {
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
                .disabled(!canSave)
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
                if !editsSavedMeal {
                    Button(action: saveForReuse) {
                        Label("Save for Re-Use", systemImage: "square.and.arrow.down")
                    }
                    .tint(settings.fgColor)
                }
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

    /// A saved food changed: the draft's copies follow (saved meals already
    /// did), and so does the starting point, so the library edit alone
    /// doesn't count as a change to discard.
    private func applyLibraryEdit(_ food: Food) {
        for i in draft.foods.indices where draft.foods[i].foodId == food.id {
            draft.foods[i].refresh(from: food)
        }
        for i in original.foods.indices where original.foods[i].foodId == food.id {
            original.foods[i].refresh(from: food)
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

    private func remove(_ food: MealFood) {
        nameFocused = false
        withAnimation { draft.foods.removeAll { $0.id == food.id } }
    }

    private func toggleEditing() {
        nameFocused = false
        withAnimation { isEditingList.toggle() }
    }

    private func save() {
        nameFocused = false
        if editsSavedMeal {
            if let problem = mealPlan.savedMealProblem(draft) {
                refuse(problem, focusName: Validation.trimmedName(draft.name) == nil)
                return
            }
            mealPlan.updateSavedMeal(draft)
        } else {
            guard slotExists else { return }
            mealPlan.saveMeal(draft, at: slot)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // Opened in View: back to it, showing what was saved (a meal saved
        // with no name and no food is nothing planned: then close).
        if opensInView, !editsSavedMeal, let saved = mealPlan.meal(at: slot) {
            isEditingList = false
            withAnimation(.easeInOut(duration: 0.25)) {
                draft = saved
                original = saved
                isViewing = true
            }
        } else {
            dismiss()
        }
    }

    // MARK: - View / Edit, Cancel

    private func startEditing() {
        withAnimation(.easeInOut(duration: 0.25)) { isViewing = false }
    }

    private func attemptCancel() {
        nameFocused = false
        if draft != original {
            showDiscard = true
        } else {
            discardChanges()
        }
    }

    /// Cancel: back to View as it was, or close.
    private func discardChanges() {
        isEditingList = false
        if opensInView {
            withAnimation(.easeInOut(duration: 0.25)) {
                draft = original
                isViewing = true
            }
        } else {
            dismiss()
        }
    }

    // MARK: - save for re-use

    /// Keeps a copy of the meal in the saved meals (Re-Use a Meal). The
    /// editor stays open; the slot itself still saves with Save.
    private func saveForReuse() {
        nameFocused = false
        switch mealPlan.checkSave(draft) {
        case .needsName:
            refuse("Name this meal first, then save it for re-use.", focusName: true)
        case .needsFood:
            refuse("Add a food first, then save it for re-use.", focusName: false)
        case .new:
            if let saved = mealPlan.addSavedMeal(draft) {
                link(to: saved)
                confirm("Saved \u{201C}\(saved.name)\u{201D}. Re-use it from any empty meal.")
            }
        case .unchanged(let existing):
            link(to: existing)
            confirm("\u{201C}\(existing.name)\u{201D} is already saved, just like this.")
        case .differs(let existing):
            conflict = existing
        }
    }

    private func replaceSavedMeal(_ existing: Meal) {
        conflict = nil
        if let saved = mealPlan.replaceSavedMeal(id: existing.id, with: draft) {
            link(to: saved)
            confirm("Updated saved meal \u{201C}\(saved.name)\u{201D}.")
        } else {
            refuse("That saved meal is gone. Save again to keep this one.", focusName: false)
        }
    }

    private func saveAsNewSavedMeal() {
        conflict = nil
        guard let saved = mealPlan.addSavedMeal(draft) else { return }
        let renamed = saved.name != Validation.trimmedName(draft.name)
        link(to: saved)
        confirm(renamed ? "Saved as \u{201C}\(saved.name)\u{201D}: that name was taken."
                        : "Saved \u{201C}\(saved.name)\u{201D}. Re-use it from any empty meal.")
    }

    /// The draft follows the saved meal it now matches, so saving again
    /// updates that one (the link goes into the slot with Save).
    private func link(to saved: Meal) {
        draft.savedMealId = saved.id
        draft.name = saved.name
    }

    private func confirm(_ text: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        toast = MealToast(text: text, symbol: "checkmark.circle.fill")
    }

    private func refuse(_ text: String, focusName: Bool) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        toast = MealToast(text: text, symbol: "exclamationmark.circle.fill", isProblem: true)
        if focusName { nameFocused = true }
    }
}
