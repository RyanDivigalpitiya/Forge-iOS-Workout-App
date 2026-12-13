import Foundation

/// Meal Plans' state: the targets (Set Meal Targets), the day's meals (one
/// per slot) and the saved foods. Persists each to its own UserDefaults key.
///
/// Fail loud: if stored data can't be decoded it is left untouched (never
/// overwritten) and `loadError` says so, for a banner on Meal Plans.
final class MealPlanViewModel: ObservableObject {

    @Published private(set) var targets: MealTargetsSettings?
    /// One entry per meal slot (`targets.mealCount` long); nil = nothing planned.
    @Published private(set) var meals: [Meal?]
    @Published private(set) var library: [Food]
    @Published private(set) var loadError: String?

    static let targetsKey = "mealTargets"
    static let planKey = "mealPlan"
    static let libraryKey = "foodLibrary"

    private let userDefaults: UserDefaults
    /// Keys whose stored data failed to decode: never written over.
    private var unreadableKeys: Swift.Set<String> = []

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.targets = nil
        self.meals = []
        self.library = []
        self.targets = load(MealTargetsSettings.self, key: Self.targetsKey)
        self.meals = load([Meal?].self, key: Self.planKey) ?? []
        self.library = load([Food].self, key: Self.libraryKey) ?? []
        // Unreadable targets: leave the plan exactly as loaded (trimming it to
        // zero slots and saving would write over a good plan).
        if !targetsUnreadable { syncSlots() }
    }

    /// The stored targets exist but couldn't be decoded. Nothing that would
    /// replace them (or the plan sized by them) is allowed until fixed.
    var targetsUnreadable: Bool { unreadableKeys.contains(Self.targetsKey) }

    // MARK: - derived

    var daily: MealTargetsCalculator.Daily? {
        targets.map(MealTargetsCalculator.daily(for:))
    }

    /// Meals' targets minus the daily targets; all zero when they add up.
    var targetsMismatch: Macros {
        guard let targets, let daily else { return .zero }
        return MealTargetsCalculator.mismatch(daily: daily.macros, meals: targets.meals)
    }

    var mealTargetsAddUp: Bool { targetsMismatch.isZero }

    /// Every meal's target as the screens show it: whole numbers that add up
    /// to the daily targets. The stored targets carry fractions of a gram.
    var shownMealTargets: [Macros] {
        targets.map { MealTargetsCalculator.displayed($0.meals) } ?? []
    }

    func mealTarget(at slot: Int) -> Macros? {
        let shown = shownMealTargets
        return shown.indices.contains(slot) ? shown[slot] : nil
    }

    func meal(at slot: Int) -> Meal? {
        meals.indices.contains(slot) ? meals[slot] : nil
    }

    /// Everything planned across the day.
    var dayTotals: Macros { Macros.sum(meals.compactMap { $0?.totals }) }

    // MARK: - targets

    /// First visit: targets from the latest weigh-in and saved height.
    func startTargetsIfNeeded(weightLbs: Double?, heightCm: Double?) {
        guard targets == nil else { return }
        guard !targetsUnreadable else {
            Log.debug("[MealPlans] not starting new targets: the stored ones couldn't be read")
            return
        }
        targets = .starting(weightLbs: weightLbs, heightCm: heightCm)
        syncSlots()
        saveAll()
    }

    /// Steps 1–3 other than the meal count. Locked meals keep their values;
    /// the unlocked ones re-split what's left.
    func updateInputs(_ change: (inout MealTargetsSettings) -> Void) {
        guard let before = targets else { return }
        var t = before
        let count = t.mealCount
        change(&t)
        t.mealCount = count
        t.weightLbs = t.weightLbs.clamped(to: MealTargetsSettings.weightLbsRange)
        t.heightCm = t.heightCm.clamped(to: MealTargetsSettings.heightCmRange)
        t.ratePerWeekLbs = t.ratePerWeekLbs.clamped(to: MealTargetsSettings.rateRange)
        t.proteinPerLb = t.proteinPerLb.clamped(to: MealTargetsSettings.proteinPerLbRange)
        // Nothing changed (a stepper at its limit): don't re-split, which
        // would undo hand-tuned unlocked meals.
        guard t != before else { return }
        t.meals = MealTargetsCalculator.resplit(daily: MealTargetsCalculator.daily(for: t).macros, meals: t.meals)
        targets = t
        save(targets, key: Self.targetsKey)
    }

    /// Slots past `count` that hold a planned meal (they'd be removed).
    func slotsLosingMeals(ifCountBecomes count: Int) -> [Int] {
        meals.indices.filter { $0 >= count && meals[$0] != nil }
    }

    func setMealCount(_ count: Int) {
        guard var t = targets else { return }
        let n = count.clamped(to: MealTargetsSettings.mealCountRange)
        guard n != t.mealCount else { return }
        t.mealCount = n
        t.meals = MealTargetsCalculator.resized(t.meals, to: n, daily: MealTargetsCalculator.daily(for: t).macros)
        targets = t
        syncSlots()
        saveAll()
    }

    /// One notch on a meal's target, the rest of the meal moving with it; an
    /// unlocked other meal makes up for it.
    func adjustMealTarget(slot: Int, kind: MacroKind, direction: Int) {
        guard var t = targets, let daily else { return }
        t.meals = MealTargetsCalculator.adjust(t.meals, index: slot, kind: kind, direction: direction,
                                               daily: daily.macros)
        targets = t
        save(targets, key: Self.targetsKey)
    }

    /// A wheel jump: as many one-notch adjustments as it takes to get from
    /// the shown value to `value`, each made up by an unlocked other meal,
    /// saved once.
    func setMealTarget(slot: Int, kind: MacroKind, to value: Double) {
        guard var t = targets, let daily, let shown = mealTarget(at: slot) else { return }
        let notches = Int(((value - shown[kind]) / kind.targetNotch).rounded())
        guard notches != 0 else { return }
        for _ in 0..<abs(notches) {
            t.meals = MealTargetsCalculator.adjust(t.meals, index: slot, kind: kind, direction: notches.signum(),
                                                   daily: daily.macros)
        }
        targets = t
        save(targets, key: Self.targetsKey)
    }

    /// True when every meal is unlocked and the daily targets are split evenly
    /// (to a thousandth: moving a notch out and back can leave float dust).
    var mealSplitIsEven: Bool {
        guard let t = targets, let daily else { return true }
        let unlocked = t.meals.map { MealTarget(macros: $0.macros, locked: false) }
        let even = MealTargetsCalculator.resplit(daily: daily.macros, meals: unlocked)
        return zip(t.meals, even).allSatisfy { meal, evenMeal in
            !meal.locked && MacroKind.allCases.allSatisfy { abs(meal.macros[$0] - evenMeal.macros[$0]) < 0.001 }
        }
    }

    /// Reset: unlock every meal and split the daily targets evenly again.
    func resetMealSplit() {
        guard var t = targets, let daily else { return }
        let unlocked = t.meals.map { MealTarget(macros: $0.macros, locked: false) }
        t.meals = MealTargetsCalculator.resplit(daily: daily.macros, meals: unlocked)
        targets = t
        save(targets, key: Self.targetsKey)
    }

    func toggleLock(slot: Int) {
        guard var t = targets, t.meals.indices.contains(slot) else { return }
        t.meals[slot].locked.toggle()
        targets = t
        save(targets, key: Self.targetsKey)
    }

    // MARK: - meals

    func saveMeal(_ meal: Meal, at slot: Int) {
        guard meals.indices.contains(slot) else { return }
        var cleaned = meal
        cleaned.name = Validation.trimmedName(meal.name) ?? ""
        // No name and no food is nothing planned, not an empty plan.
        meals[slot] = (cleaned.name.isEmpty && cleaned.foods.isEmpty) ? nil : cleaned
        markUsed(cleaned.foods.map(\.foodId))
        save(meals, key: Self.planKey)
    }

    func clearMeal(at slot: Int) {
        guard meals.indices.contains(slot) else { return }
        meals[slot] = nil
        save(meals, key: Self.planKey)
    }

    // MARK: - food library

    @discardableResult
    func createFood(name: String, serving: ServingSize, perServing: Macros) -> Food {
        let food = Food(name: Validation.trimmedFoodName(name) ?? name, serving: serving, perServing: perServing)
        library.append(food)
        save(library, key: Self.libraryKey)
        return food
    }

    /// Saves a food picked from a database (Health Canada's list). A food from
    /// the same source already saved is used instead, so the library never
    /// holds it twice.
    @discardableResult
    func saveDatabaseFood(_ food: Food) -> Food {
        if let source = food.source,
           let existing = library.first(where: { $0.source?.database == source.database && $0.source?.code == source.code }) {
            return existing
        }
        var saved = food
        saved.name = Validation.trimmedFoodName(food.name) ?? food.name
        library.append(saved)
        save(library, key: Self.libraryKey)
        return saved
    }

    /// Codes of the saved foods that came from `database` (search leaves them
    /// out of that database's results; the saved copy is listed instead).
    func savedCodes(from database: FoodSource.Database) -> Swift.Set<String> {
        Swift.Set(library.compactMap { $0.source?.database == database ? $0.source?.code : nil })
    }

    /// Saves an edited food and updates every meal that uses it.
    func updateFood(_ food: Food) {
        guard let index = library.firstIndex(where: { $0.id == food.id }) else { return }
        var edited = food
        edited.name = Validation.trimmedFoodName(food.name) ?? library[index].name
        library[index] = edited
        for slot in meals.indices {
            guard var meal = meals[slot] else { continue }
            var changed = false
            for i in meal.foods.indices where meal.foods[i].foodId == edited.id {
                meal.foods[i].refresh(from: edited)
                changed = true
            }
            if changed { meals[slot] = meal }
        }
        save(library, key: Self.libraryKey)
        save(meals, key: Self.planKey)
    }

    /// Removes a saved food. Meals keep their copies of it.
    func deleteFood(id: UUID) {
        library.removeAll { $0.id == id }
        save(library, key: Self.libraryKey)
    }

    func food(id: UUID) -> Food? { library.first { $0.id == id } }

    /// Saved foods whose name contains `query` (any case); recently used first.
    func search(_ query: String) -> [Food] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = q.isEmpty ? library : library.filter { $0.name.localizedCaseInsensitiveContains(q) }
        return matches.sorted { a, b in
            switch (a.lastUsed, b.lastUsed) {
            case let (x?, y?) where x != y: return x > y
            case (.some, .none): return true
            case (.none, .some): return false
            default: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }

    func markUsed(_ ids: [UUID], at date: Date = Date()) {
        guard !ids.isEmpty else { return }
        let set = Swift.Set(ids)
        var changed = false
        for i in library.indices where set.contains(library[i].id) {
            library[i].lastUsed = date
            changed = true
        }
        if changed { save(library, key: Self.libraryKey) }
    }

    // MARK: - persistence

    /// Keeps `meals` one per slot.
    private func syncSlots() {
        let count = targets?.mealCount ?? 0
        if meals.count > count { meals = Array(meals.prefix(count)) }
        while meals.count < count { meals.append(nil) }
    }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = userDefaults.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            unreadableKeys.insert(key)
            loadError = "Couldn't read saved meal plans (\(key)). They've been left as they are."
            Log.debug("[MealPlans] decode \(key) failed: \(error)")
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard !unreadableKeys.contains(key) else {
            Log.debug("[MealPlans] not saving \(key): its stored data couldn't be read")
            return
        }
        do {
            userDefaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            loadError = "Couldn't save meal plans (\(key))."
            Log.debug("[MealPlans] encode \(key) failed: \(error)")
        }
    }

    private func saveAll() {
        save(targets, key: Self.targetsKey)
        save(meals, key: Self.planKey)
        save(library, key: Self.libraryKey)
    }
}

#if DEBUG
extension MealPlanViewModel {
    /// The planned day on the design canvas, for previews and -ForgeQA.
    static func seedMock(into defaults: UserDefaults) {
        var targets = MealTargetsSettings(mealCount: 4, weightLbs: 150, heightCm: 68 * 2.54, goal: .gain,
                                          ratePerWeekLbs: 1, proteinPerLb: 1.2, meals: [])
        targets.meals = MealTargetsCalculator.resized([], to: 4, daily: MealTargetsCalculator.daily(for: targets).macros)
        let foods = mockFoods
        func item(_ name: String, _ amount: Double, _ unit: ServingUnit) -> MealFood {
            MealFood(food: foods.first { $0.name == name }!, amount: ServingSize(amount: amount, unit: unit))
        }
        let meals: [Meal?] = [
            Meal(name: "Oats & Whey", foods: [item("Rolled Oats", 1.5, .cup), item("Whey Protein", 1, .piece), item("Peanut Butter", 1.5, .tbsp), item("Honey", 0.5, .tbsp)]),
            Meal(name: "Chicken & Rice", foods: [item("Chicken Breast", 125, .g), item("White Rice, cooked", 2, .cup), item("Olive Oil", 1, .tbsp)]),
            Meal(name: "Salmon & Potatoes", foods: [item("Salmon", 150, .g), item("Potato, baked", 400, .g), item("Broccoli", 2, .cup)]),
            nil
        ]
        let encoder = JSONEncoder()
        defaults.set(try? encoder.encode(targets), forKey: targetsKey)
        defaults.set(try? encoder.encode(meals), forKey: planKey)
        defaults.set(try? encoder.encode(foods), forKey: libraryKey)
    }

    static var mockFoods: [Food] {
        [
            Food(name: "Chicken Breast", serving: ServingSize(amount: 100, unit: .g), perServing: Macros(calories: 165, protein: 31, carbs: 0, fat: 4)),
            Food(name: "White Rice, cooked", serving: ServingSize(amount: 1, unit: .cup), perServing: Macros(calories: 205, protein: 4, carbs: 45, fat: 0)),
            Food(name: "Olive Oil", serving: ServingSize(amount: 1, unit: .tbsp), perServing: Macros(calories: 120, protein: 0, carbs: 0, fat: 14)),
            Food(name: "Rolled Oats", serving: ServingSize(amount: 0.5, unit: .cup), perServing: Macros(calories: 150, protein: 5, carbs: 27, fat: 3)),
            Food(name: "Whey Protein", serving: ServingSize(amount: 1, unit: .piece), perServing: Macros(calories: 120, protein: 24, carbs: 3, fat: 1)),
            Food(name: "Banana", serving: ServingSize(amount: 1, unit: .piece), perServing: Macros(calories: 105, protein: 1, carbs: 27, fat: 0)),
            Food(name: "Peanut Butter", serving: ServingSize(amount: 2, unit: .tbsp), perServing: Macros(calories: 190, protein: 8, carbs: 7, fat: 16)),
            Food(name: "Salmon", serving: ServingSize(amount: 100, unit: .g), perServing: Macros(calories: 208, protein: 20, carbs: 0, fat: 13)),
            Food(name: "Potato, baked", serving: ServingSize(amount: 100, unit: .g), perServing: Macros(calories: 93, protein: 2, carbs: 21, fat: 0)),
            Food(name: "Broccoli", serving: ServingSize(amount: 1, unit: .cup), perServing: Macros(calories: 31, protein: 3, carbs: 6, fat: 0)),
            Food(name: "Honey", serving: ServingSize(amount: 1, unit: .tbsp), perServing: Macros(calories: 60, protein: 0, carbs: 15, fat: 0)),
            Food(name: "Greek Yogurt, plain", serving: ServingSize(amount: 170, unit: .g), perServing: Macros(calories: 100, protein: 17, carbs: 6, fat: 0))
        ]
    }
}
#endif
