import SwiftUI

/// Add Food, one sheet that morphs between stages: Database (search saved
/// foods, listed under History, and Health Canada's Canadian Nutrient File
/// as you type), Scan Barcode (`BarcodeScanStage`: saved foods, the bundled
/// lists, then Open Food Facts online), New Entry / Edit Entry / Scanned Food
/// (name, serving size, macros in that serving; Scanned Food is New Entry
/// filled in from the product, so a wrong value can be fixed before it's
/// saved: Ryan, 2026-12-13), and Choose Amount (how much of a food goes in
/// the meal; once it's in, the food card's serving wheel changes it). A
/// Health Canada food is saved to the library when it goes into a meal; a
/// scanned product when Scanned Food's Save is tapped.
/// Once a food is added the sheet closes (Ryan, 2026-12-13), back to the meal
/// it went into. (In code the Database stage is still `.history`.)
struct AddFoodSheet: View {

    enum Mode {
        /// From Add Food: Database first.
        case add
        /// From a food card's pencil. `library` is nil when the saved food has
        /// been deleted: then only the meal's copy changes.
        case editEntry(MealFood, library: Food?)
    }

    enum Stage: Hashable { case history, scan, scannedEntry, newEntry, editEntry, amount }

    let mode: Mode
    var onAdd: (MealFood) -> Void = { _ in }
    var onFoodUpdated: (Food) -> Void = { _ in }
    var onCopyEdited: (MealFood) -> Void = { _ in }

    @EnvironmentObject var mealPlan: MealPlanViewModel
    @EnvironmentObject var settings: GlobalSettings
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var database = FoodDatabase.shared

    @State private var stage: Stage
    @State private var detent: PresentationDetent
    @State private var query = ""
    @State private var entry: EntryDraft
    /// Edit Entry opened from History goes back there; from a food card it closes.
    @State private var editReturnsToHistory: Bool
    @State private var amountFood: Food?
    /// The Health Canada food on Choose Amount, not saved yet: its piece size
    /// and volume form can still be picked. Nil for a saved food.
    @State private var amountEntry: FoodDatabase.Entry?
    /// The product Scanned Food was filled in from: its label serving and
    /// any problem with its values.
    @State private var scannedProduct: BarcodeDatabase.Product?
    @State private var amount: ServingSize
    /// Where Choose Amount's back button goes (Database, or Scan Barcode);
    /// nil: no back button, it closes.
    @State private var amountBack: Stage?
    @State private var width: CGFloat = 0
    /// One macro column's width in New / Edit Entry; its wheel is sized from it.
    @State private var macroColumnWidth: CGFloat = 0
    /// The closed Duo's side column, which this sheet spans: its clock and
    /// status draw over the sheet's right edge, so the content keeps clear of it.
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
        /// Kept from the food being edited.
        var weights: GramWeights?
        var source: FoodSource?
        /// The barcode it's saved under: kept when editing, or the scan that
        /// found nothing (`Barcode.key`).
        var barcode: String?
        /// A database food's own values for `serving`, unrounded, until a macro
        /// wheel is moved: a new serving rescales them (Health Canada's values in
        /// another serving size) and Save keeps them exact. Nil for the user's
        /// own numbers.
        var exact: Macros?

        init() {}

        init(food: Food) {
            foodId = food.id
            name = food.name
            serving = food.serving
            values = Self.rounded(food.perServing)
            weights = food.weights
            source = food.source
            barcode = food.barcode
            if let source = food.source, !source.edited { exact = food.perServing }
        }

        var macros: Macros {
            Macros(calories: Double(values[0]), protein: Double(values[1]),
                   carbs: Double(values[2]), fat: Double(values[3]))
        }

        static func rounded(_ macros: Macros) -> [Int] {
            MacroKind.allCases.map { Int(macros[$0].rounded()) }
        }

        /// Moves the serving to `new`. A database food's untouched values
        /// follow it when the two convert; otherwise they become the user's.
        mutating func setServing(_ new: ServingSize) {
            if let current = exact {
                if let same = serving.unit.convert(serving.amount, to: new.unit, weights: weights), same > 0 {
                    let scaled = current * (new.amount / same)
                    exact = scaled
                    values = Self.rounded(scaled)
                } else {
                    exact = nil
                }
            }
            serving = new
        }

        /// A macro wheel moved: the values are the user's from now on.
        mutating func valuesChanged() {
            if let current = exact, values != Self.rounded(current) { exact = nil }
        }

        var savedMacros: Macros { exact ?? macros }

        /// The source, marked edited once its values were changed by hand.
        var savedSource: FoodSource? {
            guard var source else { return nil }
            if exact == nil { source.edited = true }
            return source
        }
    }

    private static let amountDetent: PresentationDetent = .height(600)
    /// Search Food and Enter Food Name: big, with room above and below.
    private static let bigFieldSize: CGFloat = 26
    private static let bigFieldMargin: CGFloat = 12

    init(mode: Mode,
         onAdd: @escaping (MealFood) -> Void = { _ in },
         onFoodUpdated: @escaping (Food) -> Void = { _ in },
         onCopyEdited: @escaping (MealFood) -> Void = { _ in }) {
        self.mode = mode
        self.onAdd = onAdd
        self.onFoodUpdated = onFoodUpdated
        self.onCopyEdited = onCopyEdited
        switch mode {
        case .add:
            _stage = State(initialValue: .history)
            _detent = State(initialValue: .large)
            _entry = State(initialValue: EntryDraft())
            _editReturnsToHistory = State(initialValue: true)
            _amount = State(initialValue: ServingSize(amount: 100, unit: .g))
            _amountBack = State(initialValue: .history)
        case .editEntry(let item, let library):
            var draft = EntryDraft(food: library ?? Food(id: item.foodId, name: item.name, serving: item.serving,
                                                         perServing: item.perServing, weights: item.weights,
                                                         source: item.source))
            if library == nil { draft.copy = item; draft.foodId = nil }
            _stage = State(initialValue: .editEntry)
            _detent = State(initialValue: .large)
            _entry = State(initialValue: draft)
            _editReturnsToHistory = State(initialValue: false)
            _amount = State(initialValue: item.amount)
            _amountBack = State(initialValue: nil)
        }
    }

    private var isAddMode: Bool {
        if case .add = mode { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 12) {
            topBar
            if isAddMode && stage != .amount && stage != .scan && stage != .scannedEntry {
                Picker("Add Food", selection: tabBinding) {
                    Text("Database").tag(Stage.history)
                    Text(stage == .editEntry ? "Edit Entry" : "New Entry")
                        .tag(stage == .editEntry ? Stage.editEntry : Stage.newEntry)
                }
                .pickerStyle(.segmented)
            }
            switch stage {
            case .history: historyStage
            case .scan: BarcodeScanStage(onOutcome: handleScan)
            case .newEntry, .editEntry, .scannedEntry: entryStage
            case .amount: amountStage
            }
        }
        // Closed Duo: everything keeps clear of the side column, not only the
        // header. Its clock and status (and Now Playing above them) reach a
        // different depth with what's on screen, and Edit Entry's serving
        // stepper ended up under them. Every stage is then centred under the
        // title too. 0 everywhere else.
        .padding(.trailing, sideColumnInset)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MealStyle.sheet.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .forgeSheetSpansSideColumn()
        // Read outside forgeSheetSpansSideColumn(): inside it the content
        // ignores the side column's inset, so it read as 0 and the tabs ran
        // under the clock.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { sideColumnInset = $0 }
        .presentationDetents([Self.amountDetent, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
        .onAppear { if isAddMode { database.loadIfNeeded() } }
    }

    // MARK: - chrome

    private var title: String {
        switch stage {
        case .history, .newEntry: return "Add Food"
        case .scan: return "Scan Barcode"
        case .scannedEntry: return "Scanned Food"
        case .editEntry: return "Edit Entry"
        case .amount: return "Choose Amount"
        }
    }

    /// Where the back button goes; nil when there is none (the X closes).
    private var backTarget: Stage? {
        switch stage {
        case .scan: return .history
        case .scannedEntry: return .scan
        case .editEntry: return editReturnsToHistory ? .history : nil
        case .amount: return amountBack
        case .history, .newEntry: return nil
        }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Group {
                if let backTarget {
                    Button { go(backTarget) } label: {
                        Image(systemName: "arrow.left.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(settings.fgColor)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(backTarget == .scan ? "Back to Scan Barcode" : "Back to Database")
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
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = mealPlan.search(query)
        let found = database.search(typed, excluding: mealPlan.savedCodes(from: .canadianNutrientFile))
        // FoodDatabase.search needs 2+ characters.
        let searchesDatabase = FoodDatabase.words(typed).joined().count >= 2
        let databaseSettled: Bool = {
            switch database.state {
            case .loaded, .failed: return true
            case .notLoaded, .loading: return false
            }
        }()
        return VStack(spacing: 12) {
            HStack(spacing: 0) {
                // Balances the scan button, so the typed text stays centred.
                Color.clear.frame(width: 44, height: 44)
                TextField("", text: $query, prompt: Text("Search Food").foregroundColor(MealStyle.tertiary))
                    .font(.system(size: Self.bigFieldSize, weight: .bold))
                    .foregroundStyle(settings.fgColor)
                    .multilineTextAlignment(.center)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($focusedField, equals: .search)
                    .accessibilityLabel("Search foods")
                    // No fill or border: this is room around the text, not a box.
                    .padding(.vertical, Self.bigFieldMargin)
                Button { go(.scan) } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scan Barcode")
            }
            if typed.isEmpty && mealPlan.library.isEmpty {
                MealEmptyState(title: "Search for a food",
                               message: "Type to search Health Canada's Canadian Nutrient File, scan a package\u{2019}s barcode, or make your own in New Entry. Foods you add are kept here under History.",
                               buttonTitle: "New Entry",
                               action: { startNewEntry(named: "") }) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36))
                        .foregroundStyle(MealStyle.tertiary)
                }
                .frame(maxHeight: .infinity)
            } else if !typed.isEmpty && saved.isEmpty && found.isEmpty && (!searchesDatabase || databaseSettled) {
                MealEmptyState(title: "No food matches \u{201C}\(typed)\u{201D}",
                               message: databaseFailureMessage ?? "Make it once in New Entry and it will be here next time.",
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
                        // History: the saved foods, recent first (all of them,
                        // or the ones matching what's typed).
                        if !mealPlan.library.isEmpty {
                            Section {
                                ForEach(saved) { food in
                                    resultCard(food)
                                }
                            } header: {
                                VStack(spacing: 8) {
                                    sectionDivider("History") { HistoryIcon(size: 20) }
                                    if saved.isEmpty {
                                        Text("No saved food matches \u{201C}\(typed)\u{201D}.")
                                            .font(.system(size: 14))
                                            .foregroundStyle(MealStyle.secondary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }
                        if searchesDatabase {
                            Section {
                                ForEach(found) { entry in
                                    databaseCard(entry)
                                }
                            } header: {
                                VStack(spacing: 8) {
                                    sectionDivider("Health Canada") {
                                        Image(systemName: "building.columns")
                                            .font(.system(size: 16, weight: .semibold))
                                    }
                                    databaseStatus(foundAny: !found.isEmpty)
                                }
                                .padding(.top, mealPlan.library.isEmpty ? 0 : 12)
                            } footer: {
                                Text(FoodDatabase.attribution)
                                    .font(.system(size: 11))
                                    .foregroundStyle(MealStyle.tertiary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 4)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
    }

    private var databaseFailureMessage: String? {
        if case .failed(let message) = database.state { return message }
        return nil
    }

    /// "——  ◷ History  ——": a section's title between two hairlines.
    private func sectionDivider<Icon: View>(_ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        let glyph = icon()
        return LabeledDivider(gap: 16) {
            HStack(spacing: 8) {
                glyph
                Text(title)
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(settings.fgColor)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Loading, a failure (said, never hidden), or no match; nothing when
    /// results follow.
    @ViewBuilder
    private func databaseStatus(foundAny: Bool) -> some View {
        switch database.state {
        case .notLoaded, .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Loading Health Canada\u{2019}s foods\u{2026}")
            }
            .font(.system(size: 14))
            .foregroundStyle(MealStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(settings.fgColor)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .loaded:
            if !foundAny {
                Text("No Health Canada food matches.")
                    .font(.system(size: 14))
                    .foregroundStyle(MealStyle.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A Health Canada food, per 100 g: Add opens Choose Amount.
    private func databaseCard(_ entry: FoodDatabase.Entry) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text("Health Canada \u{00B7} per 100 g")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MealStyle.secondary)
            }
            macroTiles(entry.per100g, valueSize: 18)
            Button { openAmount(entry) } label: {
                Label("Add", systemImage: "plus.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.fgColor)
                    .padding(9)
                    .background(MealStyle.track, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add \(entry.name), from Health Canada")
        }
        .frame(maxWidth: .infinity)
        .mealCard(padding: 14, fill: MealStyle.raised)
        // The whole card adds it, not only its Add button.
        .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
        .onTapGesture { openAmount(entry) }
    }

    private func resultCard(_ food: Food) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(food.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(settings.fgColor)
                    .multilineTextAlignment(.center)
                Text((food.source.map { "\($0.label) \u{00B7} " } ?? "") + "per \(food.serving.display)")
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
                Button { openAmount(food, back: .history) } label: {
                    Label("Add", systemImage: "plus.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(settings.fgColor)
                        .padding(9)
                        .background(MealStyle.track, in: Capsule())
                }
                .accessibilityLabel("Add \(food.name)")
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .mealCard(padding: 14, fill: MealStyle.raised)
        // The whole card adds it; Edit keeps its own button (a child button
        // wins the tap over this gesture).
        .contentShape(RoundedRectangle(cornerRadius: MealStyle.cardRadius, style: .continuous))
        .onTapGesture { openAmount(food, back: .history) }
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
        // From the column's own width, never the sheet's. Wheels sized from
        // the sheet's width (with fixed-width columns) pushed the whole stage
        // wider than the sheet on the closed Duo, off its left edge (Ryan,
        // 2026-12-13). With minWidth 0 each column is its share of the row
        // and its wheel fits it.
        let wheelWidth = macroColumnWidth > 0 ? min(96, macroColumnWidth) : 64
        return ScrollView {
            VStack(spacing: 12) {
                TextField("", text: $entry.name, prompt: Text("Enter Food Name").foregroundColor(MealStyle.tertiary))
                    .font(.system(size: Self.bigFieldSize, weight: .bold))
                    .foregroundStyle(stage == .editEntry ? settings.fgColor : .white)
                    .multilineTextAlignment(.center)
                    .submitLabel(.done)
                    .focused($focusedField, equals: .name)
                    .accessibilityLabel("Food name")
                    .padding(.vertical, Self.bigFieldMargin)
                    .onChange(of: entry.name) { _, newValue in
                        if newValue.count > Validation.maxFoodNameLength {
                            entry.name = String(newValue.prefix(Validation.maxFoodNameLength))
                        }
                    }
                if let barcode = entry.barcode {
                    Label("Barcode \(Barcode.display(barcode))" + (stage == .editEntry ? "" : ": scanning it again finds this food"),
                          systemImage: "barcode")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(MealStyle.secondary)
                        .multilineTextAlignment(.center)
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
                            .frame(width: 85)
                    }
                    Picker("Serving unit", selection: Binding(get: { entry.serving.unit }, set: { newUnit in
                        // A unit that converts (170 g → 6 oz, or 100 g of egg →
                        // 2 pieces for a food with gram weights): convert, so
                        // flipping units never quietly changes what the macros are for.
                        if entry.serving.unit.convert(1, to: newUnit, weights: entry.weights) != nil {
                            entry.setServing(entry.serving.converted(to: newUnit, weights: entry.weights))
                        } else {
                            entry.setServing(ServingSize(amount: newUnit.defaultAmount, unit: newUnit))
                        }
                    })) {
                        ForEach(ServingUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .mealCard(padding: 12, fill: MealStyle.raised)

                VStack(spacing: 2) {
                    Text("Calories and macros in \(entry.serving.display)")
                    if let source = entry.savedSource {
                        Text(source.valuesNote)
                    }
                    if let product = scannedProduct, stage == .scannedEntry {
                        Text("Label serving: \(product.servingText)")
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(MealStyle.secondary)
                .multilineTextAlignment(.center)

                if stage == .scannedEntry, !scannedIssues.isEmpty {
                    issuesNote(scannedIssues)
                }

                HStack(alignment: .top, spacing: 8) {
                    ForEach(MacroKind.allCases) { kind in
                        VStack(spacing: 8) {
                            MacroIcon(kind: kind, size: 28)
                            MacroLabelChip(text: kind.title)
                            WheelStepperColumn(label: kind.title,
                                               selection: $entry.values[kind.rawValue],
                                               options: macroOptions(kind, including: entry.values[kind.rawValue]),
                                               display: { "\($0)" + kind.unitSuffix },
                                               width: wheelWidth)
                        }
                        // minWidth 0: the column is its share of the row
                        // whatever the wheel's width, so reading it can't loop.
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { macroColumnWidth = $0 }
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
                .disabled(Validation.trimmedFoodName(entry.name) == nil)
                .opacity(Validation.trimmedFoodName(entry.name) == nil ? 0.4 : 1)
                .padding(.top, 4)
                .padding(.bottom, entry.source?.database == .openFoodFacts ? 0 : 24)
                if entry.source?.database == .openFoodFacts {
                    // ODbL: the notice wherever its data is used.
                    Text(BarcodeDatabase.attribution)
                        .font(.system(size: 11))
                        .foregroundStyle(MealStyle.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 24)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: entry.values) { _, _ in entry.valuesChanged() }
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
        entry.setServing(ServingSize(amount: next.clamped(to: unit.step...unit.maxAmount), unit: unit))
    }

    private func saveEntry() {
        guard let name = Validation.trimmedFoodName(entry.name) else { return }
        focusedField = nil
        switch stage {
        case .newEntry:
            let food = mealPlan.createFood(name: name, serving: entry.serving, perServing: entry.macros,
                                           barcode: entry.barcode)
            openAmount(food, back: .history)
        case .scannedEntry:
            saveScannedEntry(name: name)
        case .editEntry:
            if let id = entry.foodId, var food = mealPlan.food(id: id) {
                food.name = name
                food.serving = entry.serving
                food.perServing = entry.savedMacros
                food.source = entry.savedSource
                mealPlan.updateFood(food)
                onFoodUpdated(food)
            } else if var copy = entry.copy {
                copy.refresh(from: Food(id: copy.foodId, name: name, serving: entry.serving, perServing: entry.savedMacros,
                                        weights: entry.weights, source: entry.savedSource))
                onCopyEdited(copy)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if editReturnsToHistory { go(.history) } else { dismiss() }
        case .history, .scan, .amount:
            break
        }
    }

    // MARK: - Choose Amount

    private func openAmount(_ food: Food, back: Stage) {
        amountEntry = nil
        amountFood = food
        amount = food.startingAmount
        amountBack = back
        go(.amount)
    }

    /// A Health Canada food: saved to the library only when it goes into the meal.
    private func openAmount(_ entry: FoodDatabase.Entry) {
        let food = FoodDatabase.food(from: entry)
        amountEntry = entry
        amountFood = food
        amount = food.startingAmount
        amountBack = .history
        go(.amount)
    }

    /// What Scan Barcode found: a saved food or a product opens Scanned Food,
    /// the New Entry form filled in from it, so a wrong value is fixed on the
    /// spot (Save updates a saved food in place); nothing usable goes to New
    /// Entry under the barcode.
    private func handleScan(_ outcome: BarcodeScanStage.Outcome) {
        switch outcome {
        case .saved(let food):
            // Every scan opens the form (Ryan, 2026-12-13: a food saved with
            // a wrong value from an earlier scan must be fixable too). Its
            // product's listed problems come along while it's untouched.
            entry = EntryDraft(food: food)
            scannedProduct = BarcodeDatabase.listedProduct(food.source)
            go(.scannedEntry)
        case .product(let product, let food):
            // Its values stay the source's own (exact) until a wheel moves.
            entry = EntryDraft(food: food)
            scannedProduct = product
            go(.scannedEntry)
        case .newEntry(let name, let barcode):
            var draft = EntryDraft()
            draft.name = String(name.prefix(Validation.maxFoodNameLength))
            draft.barcode = barcode
            entry = draft
            editReturnsToHistory = true
            go(.newEntry)
        }
    }

    /// Scanned Food's problems: as the product listed them while its values
    /// are untouched, else the live check of what's on the wheels (a saved
    /// food, or once a value moves), so fixing a wrong value clears it.
    private var scannedIssues: [BarcodeDatabase.Issue] {
        if let product = scannedProduct, entry.exact != nil { return product.issues }
        return LabelRules.issues(entry.macros, in: entry.serving)
    }

    /// Saves Scanned Food (as the source's values, or "based on" it once
    /// changed) and goes to Choose Amount; back returns to the camera.
    private func saveScannedEntry(name: String) {
        let food = Food(id: entry.foodId ?? UUID(), name: name, serving: entry.serving, perServing: entry.savedMacros,
                        weights: entry.weights, source: entry.savedSource, barcode: entry.barcode)
        let saved = mealPlan.saveScannedFood(food)
        scannedProduct = nil
        openAmount(saved, back: .scan)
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
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                    Text((food.source.map { "\($0.label) \u{00B7} " } ?? "")
                         + amountServingIntro(food)
                         + MacroKind.allCases.map { kind in
                        kind == .calories ? "\(kind.format(food.perServing[kind])) cal"
                                          : "\(kind.format(food.perServing[kind])) \(kind.title.prefix(1))"
                    }.joined(separator: " \u{00B7} "))
                        .font(.system(size: 13))
                        .foregroundStyle(MealStyle.secondary)
                        .multilineTextAlignment(.center)
                }
                Text("How much goes in this meal?")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MealStyle.titleGrey)
                WheelStepperColumn(label: "Amount", selection: $amount.amount,
                                   options: amount.unit.wheelOptions(including: amount.amount),
                                   display: { amount.unit.displayAmount($0) + " " + amount.unit.label(for: $0) },
                                   width: 130)
                let units = food.units
                if units.count > 1 {
                    Picker("Unit", selection: Binding(get: { amount.unit },
                                                      set: { amount = amount.converted(to: $0, weights: food.weights) })) {
                        ForEach(units) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: units.count > 4 ? 380 : 300)
                }
                measureRow(food)
                macroTiles(preview, valueSize: 20)
                Button(action: confirmAmount) {
                    Label("Add to Meal", systemImage: "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(13)
                        .background(settings.fgColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(amount.amount <= 0)
                .padding(.top, 4)
                Spacer(minLength: 0)
                if food.source?.database == .openFoodFacts {
                    // ODbL: the notice wherever its data is used.
                    Text(BarcodeDatabase.attribution)
                        .font(.system(size: 11))
                        .foregroundStyle(MealStyle.tertiary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    /// "Per 100 g: " for a Health Canada food, "Saved as 1 cup: " for a saved one.
    private func amountServingIntro(_ food: Food) -> String {
        if amountEntry != nil { return "Per \(food.serving.display): " }
        return "Saved as \(food.serving.display): "
    }

    /// Open Food Facts' data problems, said rather than hidden or fixed.
    private func issuesNote(_ issues: [BarcodeDatabase.Issue]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Check these numbers against the label", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(MealStyle.offTargetRed)
            ForEach(issues, id: \.self) { issue in
                Text(issue.message)
                    .font(.system(size: 13))
                    .foregroundStyle(MealStyle.titleGrey)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealCard(padding: 12, fill: MealStyle.raised)
        .accessibilityElement(children: .combine)
    }

    /// What one piece or one cup of the food weighs ("1 piece = 1 large egg,
    /// 53 g"); a menu while a Health Canada food lists several (egg sizes,
    /// banana slices or mashed). Nothing for a weight unit.
    @ViewBuilder
    private func measureRow(_ food: Food) -> some View {
        if let caption = food.weights?.caption(for: amount.unit) {
            if amount.unit == .piece, let entry = amountEntry, entry.pieces.count > 1 {
                Menu {
                    Picker("Piece", selection: pieceBinding(entry)) {
                        ForEach(entry.pieces, id: \.self) { piece in
                            Text("1 \(piece.name) \u{00B7} \(Int(piece.grams.rounded())) g").tag(piece)
                        }
                    }
                } label: {
                    measureLabel(caption, isMenu: true)
                }
                .accessibilityLabel(caption)
                .accessibilityHint("Picks the size of one piece")
            } else if amount.unit.dimension == .volume, let entry = amountEntry, entry.volumes.count > 1 {
                Menu {
                    Picker("Measured", selection: volumeBinding(entry)) {
                        ForEach(entry.volumes, id: \.self) { volume in
                            Text((volume.form.isEmpty ? "As is" : volume.form.prefix(1).uppercased() + volume.form.dropFirst())
                                 + " \u{00B7} 1 cup = \(Int((volume.gramsPerMl * ServingUnit.cup.factorToBase).rounded())) g")
                                .tag(volume)
                        }
                    }
                } label: {
                    measureLabel(caption, isMenu: true)
                }
                .accessibilityLabel(caption)
                .accessibilityHint("Picks how the food is measured by volume")
            } else {
                measureLabel(caption, isMenu: false)
            }
        }
    }

    private func measureLabel(_ caption: String, isMenu: Bool) -> some View {
        HStack(spacing: 4) {
            Text(caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if isMenu {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(isMenu ? Color.white : MealStyle.secondary)
        .padding(8)
        .background(isMenu ? MealStyle.track : Color.clear, in: Capsule())
    }

    private func pieceBinding(_ entry: FoodDatabase.Entry) -> Binding<FoodDatabase.Piece> {
        Binding(get: {
            entry.pieces.first { $0.name == amountFood?.weights?.pieceName } ?? entry.pieces[0]
        }, set: { piece in
            amountFood?.weights?.perPiece = piece.grams
            amountFood?.weights?.pieceName = piece.name
        })
    }

    private func volumeBinding(_ entry: FoodDatabase.Entry) -> Binding<FoodDatabase.Volume> {
        Binding(get: {
            entry.volumes.first { $0.form == amountFood?.weights?.volumeForm } ?? entry.volumes[0]
        }, set: { volume in
            amountFood?.weights?.perMl = volume.gramsPerMl
            amountFood?.weights?.volumeForm = volume.form
        })
    }

    private func confirmAmount() {
        guard var food = amountFood, amount.amount > 0 else { return }
        if amountEntry != nil {
            food = mealPlan.saveDatabaseFood(food)
            amountEntry = nil
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onAdd(MealFood(food: food, amount: amount))
        // The whole sheet closes, back to the meal the food went into.
        dismiss()
    }
}
