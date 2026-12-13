import Foundation
import Testing
@testable import Forge

/// Covers `MealPlanViewModel`: persistence of targets, the day's meals and the
/// food library; editing a saved food updating every meal that uses it; and
/// the meal-count change that would drop planned meals.
final class MealPlanViewModelTests {

    let suiteName: String
    let testDefaults: UserDefaults

    init() {
        suiteName = "ForgeTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)!
    }

    deinit {
        testDefaults.removePersistentDomain(forName: suiteName)
    }

    private func started() -> MealPlanViewModel {
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: 68 * 2.54)
        return vm
    }

    private func chicken(_ vm: MealPlanViewModel) -> Food {
        vm.createFood(name: "  Chicken Breast ", serving: ServingSize(amount: 100, unit: .g),
                      perServing: Macros(calories: 165, protein: 31, carbs: 0, fat: 4))
    }

    @Test func startsEmptyWithNoTargets() {
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        #expect(vm.targets == nil)
        #expect(vm.meals.isEmpty)
        #expect(vm.library.isEmpty)
        #expect(vm.loadError == nil)
    }

    @Test func firstTargetsComeFromBodyWeightAndAddUp() {
        let vm = started()
        #expect(vm.targets?.weightLbs == 150)
        #expect(vm.targets?.mealCount == 4)
        #expect(vm.meals.count == 4)
        #expect(vm.mealTargetsAddUp)
        let other = MealPlanViewModel(userDefaults: testDefaults)
        other.startTargetsIfNeeded(weightLbs: 999, heightCm: nil)
        #expect(other.targets?.weightLbs == 150, "existing targets are never replaced")
    }

    @Test func firstTargetsFallBackWithoutBodyWeight() {
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        vm.startTargetsIfNeeded(weightLbs: nil, heightCm: nil)
        #expect(vm.targets?.weightLbs == MealTargetsSettings.defaultWeightLbs)
        #expect(vm.targets?.heightCm == MealTargetsSettings.defaultHeightCm)
    }

    @Test func everythingRoundTrips() {
        let vm = started()
        vm.updateInputs { $0.goal = .gain; $0.ratePerWeekLbs = 1; $0.proteinPerLb = 1.2 }
        vm.toggleLock(slot: 0)
        vm.adjustMealTarget(slot: 1, kind: .protein, direction: 1)
        let food = chicken(vm)
        vm.saveMeal(Meal(name: "Lunch", foods: [MealFood(food: food, amount: ServingSize(amount: 150, unit: .g))]), at: 1)

        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.targets == vm.targets)
        #expect(reloaded.meals == vm.meals)
        #expect(reloaded.library == vm.library)
        #expect(reloaded.daily?.macros == Macros(calories: 3000, protein: 180, carbs: 383, fat: 83))
        #expect(reloaded.meal(at: 1)?.totals.protein == 46.5)
        #expect(reloaded.library.first?.name == "Chicken Breast")
        #expect(reloaded.library.first?.lastUsed != nil, "saving a meal marks its foods used")
    }

    @Test func changingTheGoalKeepsLockedMeals() {
        let vm = started()
        vm.toggleLock(slot: 0)
        let locked = vm.targets!.meals[0]
        vm.updateInputs { $0.goal = .gain; $0.ratePerWeekLbs = 1 }
        #expect(vm.targets!.meals[0] == locked)
        #expect(vm.mealTargetsAddUp)
    }

    @Test func lockingEveryOtherMealBreaksTheSum() {
        let vm = started()
        for slot in 0..<3 { vm.toggleLock(slot: slot) }
        vm.adjustMealTarget(slot: 3, kind: .protein, direction: 1)
        #expect(!vm.mealTargetsAddUp)
        #expect(vm.targetsMismatch.protein == 1)
        #expect(vm.targetsMismatch.calories == 4)
    }

    @Test func loweringTheMealCountReportsPlannedMealsAndDropsThem() {
        let vm = started()
        vm.saveMeal(Meal(name: "Shake"), at: 3)
        #expect(vm.slotsLosingMeals(ifCountBecomes: 3) == [3])
        #expect(vm.slotsLosingMeals(ifCountBecomes: 4) == [])
        vm.setMealCount(3)
        #expect(vm.meals.count == 3)
        #expect(vm.targets?.meals.count == 3)
        #expect(vm.mealTargetsAddUp)
        vm.setMealCount(5)
        #expect(vm.meals.count == 5)
        #expect(vm.meal(at: 4) == nil)
    }

    @Test func editingASavedFoodUpdatesEveryMealUsingIt() {
        let vm = started()
        let food = chicken(vm)
        let other = vm.createFood(name: "Rice", serving: ServingSize(amount: 1, unit: .cup),
                                  perServing: Macros(calories: 205, protein: 4, carbs: 45, fat: 0))
        vm.saveMeal(Meal(name: "A", foods: [MealFood(food: food, amount: ServingSize(amount: 200, unit: .g))]), at: 0)
        vm.saveMeal(Meal(name: "B", foods: [MealFood(food: food, amount: ServingSize(amount: 5, unit: .oz)),
                                            MealFood(food: other, amount: ServingSize(amount: 1, unit: .cup))]), at: 2)
        var edited = food
        edited.name = "Chicken Thigh"
        edited.perServing = Macros(calories: 209, protein: 26, carbs: 0, fat: 11)
        vm.updateFood(edited)

        #expect(vm.meal(at: 0)?.foods[0].name == "Chicken Thigh")
        #expect(vm.meal(at: 0)?.foods[0].amount == ServingSize(amount: 200, unit: .g), "amounts stay")
        #expect(vm.meal(at: 0)?.totals.calories == 418)
        #expect(vm.meal(at: 2)?.foods[0].name == "Chicken Thigh")
        #expect(vm.meal(at: 2)?.foods[0].amount.unit == .oz)
        #expect(vm.meal(at: 2)?.foods[1].name == "Rice", "other foods untouched")
    }

    @Test func movingAServingToAnotherKindOfUnitResetsAmountsToOneServing() {
        let vm = started()
        let food = chicken(vm)
        vm.saveMeal(Meal(name: "A", foods: [MealFood(food: food, amount: ServingSize(amount: 200, unit: .g))]), at: 0)
        var edited = food
        edited.serving = ServingSize(amount: 1, unit: .piece)
        vm.updateFood(edited)
        #expect(vm.meal(at: 0)?.foods[0].amount == ServingSize(amount: 1, unit: .piece))
    }

    @Test func deletingASavedFoodLeavesMealsAlone() {
        let vm = started()
        let food = chicken(vm)
        vm.saveMeal(Meal(name: "A", foods: [MealFood(food: food, amount: ServingSize(amount: 100, unit: .g))]), at: 0)
        vm.deleteFood(id: food.id)
        #expect(vm.library.isEmpty)
        #expect(vm.meal(at: 0)?.foods.count == 1)
    }

    @Test func searchMatchesAnyCaseAndListsRecentFirst() {
        let vm = started()
        let a = vm.createFood(name: "Chickpeas", serving: ServingSize(amount: 0.5, unit: .cup), perServing: .zero)
        let b = chicken(vm)
        _ = vm.createFood(name: "Rice", serving: ServingSize(amount: 1, unit: .cup), perServing: .zero)
        vm.markUsed([b.id], at: Date(timeIntervalSince1970: 2_000))
        vm.markUsed([a.id], at: Date(timeIntervalSince1970: 1_000))
        #expect(vm.search("CHICK").map(\.name) == ["Chicken Breast", "Chickpeas"])
        #expect(vm.search("quinoa").isEmpty)
        #expect(vm.search("").count == 3)
    }

    @Test func unreadableTargetsNeverCostThePlan() throws {
        let food = Food(name: "Rice", serving: ServingSize(amount: 1, unit: .cup), perServing: .zero)
        let plan: [Meal?] = [Meal(name: "Lunch", foods: [MealFood(food: food, amount: ServingSize(amount: 1, unit: .cup))]), nil]
        let planData = try JSONEncoder().encode(plan)
        let garbage = Data("{\"mealCount\":\"four\"}".utf8)
        testDefaults.set(planData, forKey: MealPlanViewModel.planKey)
        testDefaults.set(garbage, forKey: MealPlanViewModel.targetsKey)

        let vm = MealPlanViewModel(userDefaults: testDefaults)
        #expect(vm.targetsUnreadable)
        #expect(vm.loadError != nil)
        #expect(vm.meals.count == 2, "the plan is kept as loaded, not trimmed to zero slots")
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: nil)
        #expect(vm.targets == nil, "no new targets over unreadable ones")
        #expect(testDefaults.data(forKey: MealPlanViewModel.planKey) == planData)
        #expect(testDefaults.data(forKey: MealPlanViewModel.targetsKey) == garbage)
    }

    @Test func aStepperAtItsLimitDoesNotUndoHandTunedMeals() {
        let vm = started()
        vm.adjustMealTarget(slot: 0, kind: .protein, direction: 1)
        let tuned = vm.targets
        vm.updateInputs { $0.ratePerWeekLbs = $0.ratePerWeekLbs }
        vm.updateInputs { $0.proteinPerLb = 99 }   // clamps to 2.0: a real change
        #expect(vm.targets != tuned)
        let clamped = vm.targets
        vm.updateInputs { $0.proteinPerLb = 99 }   // already at the limit: no change
        #expect(vm.targets == clamped)
    }

    @Test func aWheelJumpIsMadeUpByTheUnlockedMeals() {
        let vm = started()
        vm.updateInputs { $0.goal = .gain; $0.ratePerWeekLbs = 1; $0.proteinPerLb = 1.2 }
        vm.toggleLock(slot: 3)
        vm.setMealTarget(slot: 0, kind: .calories, to: 900)
        #expect(vm.targets?.meals[0].macros.calories == 900)
        #expect(vm.targets?.meals[3].macros.calories == 750, "locked meal untouched")
        #expect(vm.mealTargetsAddUp)
        #expect(vm.targets?.meals[1...2].map(\.macros.calories) == [675, 675])
        // The 150 cal came with their protein, carbs and fat: 900/750 of the meal.
        #expect(vm.mealTarget(at: 0) == Macros(calories: 900, protein: 54, carbs: 115, fat: 25))
        let shown = vm.shownMealTargets
        for kind in MacroKind.allCases {
            #expect(shown.map { $0[kind] }.reduce(0, +) == vm.daily!.macros[kind], "shown meals add up")
        }
    }

    @Test func cuttingAMealTo100CalCutsItsMacrosToMatch() {
        let vm = started()
        let before = vm.targets!.meals[0].macros
        vm.setMealTarget(slot: 0, kind: .calories, to: 100)
        let after = vm.targets!.meals[0].macros
        #expect(after.calories == 100)
        for kind in [MacroKind.protein, .carbs, .fat] {
            #expect(abs(after[kind] - before[kind] * 100 / before.calories) < 1e-9)
        }
        #expect(vm.mealTargetsAddUp)
        // Every meal's protein, carbs and fat still come to about its calories.
        for meal in vm.targets!.meals {
            let m = meal.macros
            #expect(abs((m.protein * 4 + m.carbs * 4 + m.fat * 9) / m.calories - 1) < 0.02)
        }
        // The wheel's − / + land on the shown value, a notch at a time.
        vm.setMealTarget(slot: 0, kind: .calories, to: 105)
        #expect(vm.mealTarget(at: 0)?.calories == 105)
    }

    @Test func resetUnlocksEverythingAndSplitsEvenly() {
        let vm = started()
        #expect(vm.mealSplitIsEven)
        vm.toggleLock(slot: 0)
        vm.adjustMealTarget(slot: 0, kind: .fat, direction: 1)
        for slot in 1...3 { vm.toggleLock(slot: slot) }
        vm.adjustMealTarget(slot: 2, kind: .protein, direction: 1)
        #expect(!vm.mealSplitIsEven)
        #expect(!vm.mealTargetsAddUp)
        vm.resetMealSplit()
        #expect(vm.mealSplitIsEven)
        #expect(vm.mealTargetsAddUp)
        #expect(vm.targets?.meals.allSatisfy { !$0.locked } == true)
        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.targets == vm.targets)
    }

    @Test func savingANamelessEmptyMealLeavesTheSlotEmpty() {
        let vm = started()
        vm.saveMeal(Meal(name: "   "), at: 0)
        #expect(vm.meal(at: 0) == nil)
        vm.saveMeal(Meal(name: "Snack"), at: 1)
        #expect(vm.meal(at: 1)?.name == "Snack")
    }

    private var healthCanadaEgg: Food {
        Food(name: "Egg, chicken, whole, fresh or frozen, raw", serving: ServingSize(amount: 100, unit: .g),
             perServing: Macros(calories: 152, protein: 12.268, carbs: 0.793, fat: 10.608),
             weights: GramWeights(perPiece: 52.61, pieceName: "large egg", perMl: 1.02705, volumeForm: ""),
             source: FoodSource(database: .canadianNutrientFile, code: "125"))
    }

    @Test func aDatabaseFoodIsSavedOnceWithItsWeightsAndSource() {
        let vm = started()
        let saved = vm.saveDatabaseFood(healthCanadaEgg)
        #expect(vm.library.count == 1)
        #expect(vm.savedCodes(from: .canadianNutrientFile) == ["125"])
        // Picking it again gives back the saved one, not a second copy.
        let again = vm.saveDatabaseFood(healthCanadaEgg)
        #expect(again.id == saved.id)
        #expect(vm.library.count == 1)
        // Names longer than a plan name's 50 characters are kept whole.
        var long = healthCanadaEgg
        long.name = "Cereal, ready to eat, Reese Puffs (Peanut butter), General Mills"
        long.source?.code = "1378"
        #expect(vm.saveDatabaseFood(long).name == long.name)

        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.food(id: saved.id)?.weights == healthCanadaEgg.weights)
        #expect(reloaded.food(id: saved.id)?.source == healthCanadaEgg.source)
        #expect(reloaded.loadError == nil)
    }

    @Test func editingADatabaseFoodUpdatesItsMealCopiesWeightsAndSource() {
        let vm = started()
        let egg = vm.saveDatabaseFood(healthCanadaEgg)
        vm.saveMeal(Meal(name: "Breakfast", foods: [MealFood(food: egg, amount: ServingSize(amount: 2, unit: .piece))]),
                    at: 0)
        var edited = egg
        edited.weights?.perPiece = 66.06
        edited.source?.edited = true
        vm.updateFood(edited)
        let copy = vm.meal(at: 0)?.foods.first
        #expect(copy?.amount == ServingSize(amount: 2, unit: .piece))
        #expect(copy?.weights?.perPiece == 66.06)
        #expect(copy?.source?.label == "Based on Health Canada")
        #expect(abs((copy?.macros.calories ?? 0) - 152 * 1.3212) < 0.0001)
    }

    @Test func unreadableDataIsReportedAndNeverOverwritten() {
        let garbage = Data("not json".utf8)
        testDefaults.set(garbage, forKey: MealPlanViewModel.libraryKey)
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        #expect(vm.loadError != nil)
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: nil)
        _ = vm.createFood(name: "X", serving: ServingSize(amount: 1, unit: .g), perServing: .zero)
        #expect(testDefaults.data(forKey: MealPlanViewModel.libraryKey) == garbage)
        #expect(testDefaults.data(forKey: MealPlanViewModel.targetsKey) != nil, "other keys still save")
    }
}
