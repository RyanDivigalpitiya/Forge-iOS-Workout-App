import SwiftUI

/// Add Food, one sheet that morphs between stages: History (search saved
/// foods), New Entry / Edit Entry (name, serving size, macros in that
/// serving), and Choose Amount (how much of a food goes in the meal).
/// After a food is added the sheet returns to History, so several foods can
/// go in without reopening it.
struct AddFoodSheet: View {

    enum Mode {
        /// From Add Food: History first.
        case add
        /// From a food card's pencil. `library` is nil when the saved food has
        /// been deleted: then only the meal's copy changes.
        case editEntry(MealFood, library: Food?)
        /// From a food card's amount.
        case changeAmount(MealFood)
    }

    enum Stage: Hashable { case history, newEntry, editEntry, amount }

    let mode: Mode
    var onAdd: (MealFood) -> Void = { _ in }
    var onFoodUpdated: (Food) -> Void = { _ in }
    var onCopyEdited: (MealFood) -> Void = { _ in }
    var onAmountChanged: (UUID, ServingSize) -> Void = { _, _ in }

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss

    @State private var stage: Stage
    @State private var detent: PresentationDetent
    @State private var query = ""
    @State private var addedFoodIds: Swift.Set<UUID> = []
    @State private var entry: EntryDraft
    /// Edit Entry opened from History goes back there; from a food card it closes.
    @State private var editReturnsToHistory: Bool
    @State private var amountFood: Food?
    @State private var amount: ServingSize
    @State private var amountReturnsToHistory: Bool
    @State private var width: CGFloat = 0
    /// The closed Duo's side column, which this sheet spans: its clock and
    /// status draw over the sheet's top-right, so the header keeps clear of it.
    @State private var sideColumnInset: CGFloat = 0
    @FocusState private var focusedField: Field?

    private enum Field { case search, name }

    struct EntryDraft {
        var foodId: UUID?
        /// Set when editing a meal's copy whose saved food is gone.
        var copy: MealFood?
        var name = ""
        var serving = ServingSize(amount: 100, unit: .g)
        /// Calories, then grams of protein, carbs, fat.
        var values = [0, 0, 0, 0]

        init() {}

        init(food: Food) {
            foodId = food.id
            name = food.name
            serving = food.serving
            values = MacroKind.allCases.map { Int(food.perServing[$0].rounded()) }
        }

        var macros: Macros {
            Macros(calories: Double(values[0]), protein: Double(values[1]),
                   carbs: Double(values[2]), fat: Double(values[3]))
        }
    }

    private static let amountDetent: PresentationDetent = .height(600)

    init(mode: Mode,
         onAdd: @escaping (MealFood) -> Void = { _ in },
         onFoodUpdated: @escaping (Food) -> Void = { _ in },
         onCopyEdited: @escaping (MealFood) -> Void = { _ in },
         onAmountChanged: @escaping (UUID, ServingSize) -> Void = { _, _ in }) {
        self.mode = mode
        self.onAdd = onAdd
        self.onFoodUpdated = onFoodUpdated
        self.onCopyEdited = onCopyEdited
        self.onAmountChanged = onAmountChanged
        switch mode {
        case .add:
            _stage = State(initialValue: .history)
            _detent = State(initialValue: .large)
            _entry = State(initialValue: EntryDraft())
            _editReturnsToHistory = State(initialValue: true)
            _amount = State(initialValue: ServingSize(amount: 100, unit: .g))
            _amountReturnsToHistory = State(initialValue: true)
        case .editEntry(let item, let library):
            var draft = EntryDraft(food: library ?? Food(id: item.foodId, name: item.name, serving: item.serving,
                                                         perServing: item.perServing))
            if library == nil { draft.copy = item; draft.foodId = nil }
            _stage = State(initialValue: .editEntry)
            _detent = State(initialValue: .large)
            _entry = State(initialValue: draft)
            _editReturnsToHistory = State(initialValue: false)
            _amount = State(initialValue: item.amount)
            _amountReturnsToHistory = State(initialValue: false)
        case .changeAmount(let item):
            _stage = State(initialValue: .amount)
            _detent = State(initialValue: Self.amountDetent)
            _entry = State(initialValue: EntryDraft())
            _editReturnsToHistory = State(initialValue: false)
            _amountFood = State(initialValue: Food(id: item.foodId, name: item.name, serving: item.serving,
                                                   perServing: item.perServing))
            _amount = State(initialValue: item.amount)
            _amountReturnsToHistory = State(initialValue: false)
        }
    }

    private var isAddMode: Bool {
        if case .add = mode { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 12) {
            topBar
                .padding(.trailing, sideColumnInset)
            if isAddMode && stage != .amount {
                Picker("Add Food", selection: tabBinding) {
                    Text("History").tag(Stage.history)
                    Text(stage == .editEntry ? "Edit Entry" : "New Entry")
                        .tag(stage == .editEntry ? Stage.editEntry : Stage.newEntry)
                }
                .pickerStyle(.segmented)
                .padding(.trailing, sideColumnInset)
            }
            switch stage {
            case .history: historyStage
            case .newEntry, .editEntry: entryStage
            case .amount: amountStage
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MealStyle.sheet.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { sideColumnInset = $0 }
        .forgeSheetSpansSideColumn()
        .presentationDetents([Self.amountDetent, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
    }

    // MARK: - chrome

    private var title: String {
        switch stage {
        case .history, .newEntry: return "Add Food"
        case .editEntry: return "Edit Entry"
        case .amount:
            if case .changeAmount = mode { return "Change Amount" }
            return "Choose Amount"
        }
    }

    private var showsBack: Bool {
        (stage == .editEntry && editReturnsToHistory) || (stage == .amount && amountReturnsToHistory)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Group {
                if showsBack {
                    Button { go(.history) } label: {
                        Image(systemName: "arrow.left.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(settings.fgColor)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Back to History")
                } else {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.gray)
                            .frame(width: 28, height: 28)
                            .background(GlobalSettings.shared.buttonCircleBgColor, in: Circle())
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                }
            }
            .buttonStyle(.plain)
            .frame(width: 44)
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(settings.fgColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private var tabBinding: Binding<Stage> {
        Binding(get: { stage == .history ? .history : stage }, set: { newStage in
            if newStage == .history {
                go(.history)
            } else if stage == .history {
                entry = EntryDraft()
                editReturnsToHistory = true
                go(.newEntry)
            }
        })
    }

    private func go(_ next: Stage) {
        focusedField = nil
        withAnimation(.easeInOut(duration: 0.3)) {
            stage = next
            detent = next == .amount ? Self.amountDetent : .large
        }
    }

    // MARK: - History

    private var historyStage: some View {
        let results = mealPlan.search(query)
        return VStack(spacing: 12) {
            TextField("", text: $query, prompt: Text("Search Food").foregroundColor(MealStyle.tertiary))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(settings.fgColor)
                .multilineTextAlignment(.center)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($focusedField, equals: .search)
                .accessibilityLabel("Search saved foods")
            if mealPlan.library.isEmpty {
                MealEmptyState(title: "No saved foods yet",
                               message: "Foods you make in New Entry are saved here, ready to add to any meal.",
                               buttonTitle: "New Entry",
                               action: { startNewEntry(named: "") }) {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 38))
                        .foregroundStyle(MealStyle.tertiary)
                }
                .frame(maxHeight: .infinity)
            } else if results.isEmpty {
                let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                MealEmptyState(title: "No saved food matches \u{201C}\(typed)\u{201D}",
                               message: "Make it once in New Entry and it will be here next time.",
                               buttonTitle: "Create \u{201C}\(typed.prefix(1).uppercased() + typed.dropFirst())\u{201D}",
                               action: { startNewEntry(named: typed.prefix(1).uppercased() + typed.dropFirst()) }) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundStyle(MealStyle.tertiary)
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                             count: width >= 560 ? 2 : 1), spacing: 12) {
                        ForEach(results) { food in
                            resultCard(food)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
    }

    private func resultCard(_ food: Food) -> some View {
        let added = addedFoodIds.contains(food.id)
        return VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(food.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(settings.fgColor)
                    .multilineTextAlignment(.center)
                Text("per \(food.serving.display)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MealStyle.secondary)
            }
            macroTiles(food.perServing, valueSize: 18)
            HStack(spacing: 12) {
                Button { startEditEntry(food) } label: {
                    Label("Edit", systemImage: "pencil.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                        .padding(9)
                        .background(MealStyle.track, in: Capsule())
                }
                .accessibilityLabel("Edit \(food.name)")
                Button { openAmount(food, returnsToHistory: true) } label: {
                    Label(added ? "Added" : "Add", systemImage: added ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(added ? Color.black : settings.fgColor)
                        .padding(9)
                        .background(added ? settings.fgColor : MealStyle.track, in: Capsule())
                }
                .accessibilityLabel(added ? "Add \(food.name) again" : "Add \(food.name)")
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .mealCard(padding: 14, fill: MealStyle.raised)
        .contextMenu {
            Button(role: .destructive) {
                mealPlan.deleteFood(id: food.id)
            } label: {
                Label("Delete Food", systemImage: "trash")
            }
        }
    }

    private func macroTiles(_ macros: Macros, valueSize: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(MacroKind.allCases) { kind in
                VStack(spacing: 2) {
                    Text(kind.title)
                        .font(.system(size: 10, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(kind.format(macros[kind]))
                        .font(.system(size: valueSize, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(.black)
                .padding(6)
                .frame(maxWidth: .infinity)
                .background(settings.fgColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: - New Entry / Edit Entry

    private func startNewEntry(named name: String) {
        var draft = EntryDraft()
        draft.name = name
        entry = draft
        editReturnsToHistory = true
        go(.newEntry)
    }

    private func startEditEntry(_ food: Food) {
        entry = EntryDraft(food: food)
        editReturnsToHistory = true
        go(.editEntry)
    }

    private var entryStage: some View {
        let unit = entry.serving.unit
        let wheelWidth = min(96, max(64, (width - 32 - 24) / 4))
        return ScrollView {
            VStack(spacing: 12) {
                TextField("", text: $entry.name, prompt: Text("Enter Food Name").foregroundColor(MealStyle.tertiary))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(stage == .editEntry ? settings.fgColor : .white)
                    .multilineTextAlignment(.center)
                    .submitLabel(.done)
                    .focused($focusedField, equals: .name)
                    .accessibilityLabel("Food name")
                    .onChange(of: entry.name) { _, newValue in
                        if newValue.count > Validation.maxNameLength {
                            entry.name = String(newValue.prefix(Validation.maxNameLength))
                        }
                    }

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Serving size")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MealStyle.titleGrey)
                        Spacer(minLength: 4)
                        Text(entry.serving.display)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(settings.fgColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        StepperCapsule(label: "serving size",
                                       canDecrease: entry.serving.amount > unit.step,
                                       canIncrease: entry.serving.amount < unit.maxAmount,
                                       onMinus: { stepServing(-1) },
                                       onPlus: { stepServing(1) })
                            .frame(width: 76)
                    }
                    Picker("Serving unit", selection: Binding(get: { entry.serving.unit }, set: { newUnit in
                        // Same kind of unit: convert (170 g → 6 oz), so flipping
                        // units never quietly changes what the macros are for.
                        if let converted = entry.serving.unit.convert(entry.serving.amount, to: newUnit) {
                            let snapped = (converted / newUnit.step).rounded() * newUnit.step
                            entry.serving = ServingSize(amount: snapped.clamped(to: newUnit.step...newUnit.maxAmount), unit: newUnit)
                        } else {
                            entry.serving = ServingSize(amount: newUnit.defaultAmount, unit: newUnit)
                        }
                    })) {
                        ForEach(ServingUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .mealCard(padding: 12, fill: MealStyle.raised)

                Text("Calories and macros in \(entry.serving.display)")
                    .font(.system(size: 13))
                    .foregroundStyle(MealStyle.secondary)

                HStack(alignment: .top, spacing: 8) {
                    ForEach(MacroKind.allCases) { kind in
                        VStack(spacing: 8) {
                            MacroIcon(kind: kind, size: 28)
                            MacroLabelChip(text: kind.title)
                            WheelWithStepper(label: kind.title,
                                             selection: $entry.values[kind.rawValue],
                                             options: macroOptions(kind, including: entry.values[kind.rawValue]),
                                             display: { "\($0)" + kind.unitSuffix },
                                             width: wheelWidth, height: 110)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                Button(action: saveEntry) {
                    Label(stage == .editEntry ? "Save" : "Save & Choose Amount",
                          systemImage: stage == .editEntry ? "checkmark" : "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(13)
                        .background(settings.fgColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(Validation.trimmedName(entry.name) == nil)
                .opacity(Validation.trimmedName(entry.name) == nil ? 0.4 : 1)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func macroOptions(_ kind: MacroKind, including current: Int) -> [Int] {
        var values = kind == .calories ? Array(stride(from: 3000, through: 0, by: -5))
                                       : Array((0...400).reversed())
        if !values.contains(current) {
            values.append(current)
            values.sort(by: >)
        }
        return values
    }

    private func stepServing(_ direction: Int) {
        let unit = entry.serving.unit
        let next = ((entry.serving.amount + Double(direction) * unit.step) / unit.step).rounded() * unit.step
        entry.serving.amount = next.clamped(to: unit.step...unit.maxAmount)
    }

    private func saveEntry() {
        guard let name = Validation.trimmedName(entry.name) else { return }
        focusedField = nil
        switch stage {
        case .newEntry:
            let food = mealPlan.createFood(name: name, serving: entry.serving, perServing: entry.macros)
            openAmount(food, returnsToHistory: true)
        case .editEntry:
            if let id = entry.foodId, var food = mealPlan.food(id: id) {
                food.name = name
                food.serving = entry.serving
                food.perServing = entry.macros
                mealPlan.updateFood(food)
                onFoodUpdated(food)
            } else if var copy = entry.copy {
                copy.refresh(from: Food(id: copy.foodId, name: name, serving: entry.serving, perServing: entry.macros))
                onCopyEdited(copy)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if editReturnsToHistory { go(.history) } else { dismiss() }
        case .history, .amount:
            break
        }
    }

    // MARK: - Choose Amount

    private func openAmount(_ food: Food, returnsToHistory: Bool) {
        amountFood = food
        amount = food.serving
        amountReturnsToHistory = returnsToHistory
        go(.amount)
    }

    @ViewBuilder
    private var amountStage: some View {
        if let food = amountFood {
            let preview = MealFood(food: food, amount: amount).macros
            VStack(spacing: 12) {
                VStack(spacing: 2) {
                    Text(food.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text("Saved as \(food.serving.display): " + MacroKind.allCases.map { kind in
                        kind == .calories ? "\(kind.format(food.perServing[kind])) cal"
                                          : "\(kind.format(food.perServing[kind])) \(kind.title.prefix(1))"
                    }.joined(separator: " · "))
                        .font(.system(size: 13))
                        .foregroundStyle(MealStyle.secondary)
                        .multilineTextAlignment(.center)
                }
                Text("How much goes in this meal?")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MealStyle.titleGrey)
                WheelWithStepper(label: "Amount", selection: $amount.amount,
                                 options: amountOptions,
                                 display: { amount.unit.displayAmount($0) + " " + amount.unit.label(for: $0) },
                                 width: 170, height: 120)
                let units = food.serving.unit.compatibleUnits
                if units.count > 1 {
                    Picker("Unit", selection: Binding(get: { amount.unit }, set: { newUnit in
                        let converted = amount.unit.convert(amount.amount, to: newUnit) ?? newUnit.defaultAmount
                        let snapped = (converted / newUnit.step).rounded() * newUnit.step
                        amount = ServingSize(amount: snapped.clamped(to: newUnit.step...newUnit.maxAmount), unit: newUnit)
                    })) {
                        ForEach(units) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 300)
                }
                macroTiles(preview, valueSize: 20)
                Button(action: confirmAmount) {
                    Label(isAddMode ? "Add to Meal" : "Save Amount", systemImage: isAddMode ? "plus" : "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(13)
                        .background(settings.fgColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(amount.amount <= 0)
                .padding(.top, 4)
                Spacer(minLength: 0)
            }
        }
    }

    /// The unit's notches, largest first, plus the current amount when a food
    /// card's stepper left it between notches.
    private var amountOptions: [Double] {
        let unit = amount.unit
        var values = Array(stride(from: unit.maxAmount, through: unit.step, by: -unit.step))
        // The wheel needs the exact value as a tag: a stepper can leave an
        // amount a hair off a notch (3.500009 tsp), which then stands in for it.
        if let near = values.firstIndex(where: { abs($0 - amount.amount) < 0.0001 }) {
            values[near] = amount.amount
        } else {
            values.append(amount.amount)
            values.sort(by: >)
        }
        return values
    }

    private func confirmAmount() {
        guard let food = amountFood, amount.amount > 0 else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        switch mode {
        case .changeAmount(let item):
            onAmountChanged(item.id, amount)
            dismiss()
        case .add, .editEntry:
            onAdd(MealFood(food: food, amount: amount))
            addedFoodIds.insert(food.id)
            if amountReturnsToHistory {
                query = ""
                go(.history)
            } else {
                dismiss()
            }
        }
    }
}
