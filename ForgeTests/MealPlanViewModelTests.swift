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

    // MARK: - saved meals (Re-Use a Meal)

    private func lunch(_ vm: MealPlanViewModel, name: String = "Lunch", grams: Double = 150) -> Meal {
        Meal(name: name, foods: [MealFood(food: chicken(vm), amount: ServingSize(amount: grams, unit: .g))])
    }

    @Test func savingForReUseNeedsANameAndAFood() {
        let vm = started()
        #expect(vm.checkSave(Meal(name: "   ", foods: lunch(vm).foods)) == .needsName)
        #expect(vm.checkSave(Meal(name: "Lunch")) == .needsFood)
        #expect(vm.addSavedMeal(Meal(name: "", foods: lunch(vm).foods)) == nil)
        #expect(vm.addSavedMeal(Meal(name: "Lunch")) == nil)
        #expect(vm.savedMeals.isEmpty)
    }

    @Test func aSavedMealIsACopyFirstInTheListAndRoundTrips() {
        let vm = started()
        let first = vm.addSavedMeal(lunch(vm, name: "  First "))
        let meal = lunch(vm, name: "Second")
        #expect(vm.checkSave(meal) == .new)
        let saved = vm.addSavedMeal(meal)
        #expect(vm.savedMeals.map(\.name) == ["Second", "First"], "new ones go first; names trimmed")
        #expect(saved?.id != meal.id, "a copy, not the slot's meal")
        #expect(saved?.foods[0].id != meal.foods[0].id)
        #expect(saved?.foods[0].foodId == meal.foods[0].foodId)
        #expect(saved?.savedMealId == nil)
        #expect(first != nil)

        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.savedMeals == vm.savedMeals)
    }

    @Test func savingTheSameMealAgainSaysSoAndAChangedOneAsks() {
        let vm = started()
        var meal = lunch(vm)
        let saved = vm.addSavedMeal(meal)!
        meal.savedMealId = saved.id
        #expect(vm.checkSave(meal) == .unchanged(saved))
        // Same name, not linked: still found by name (any case).
        #expect(vm.checkSave(Meal(name: "LUNCH", foods: meal.foods)) == .differs(saved), "the name differs in case")
        #expect(vm.checkSave(Meal(name: "Lunch", foods: meal.foods)) == .unchanged(saved))
        // A changed amount differs.
        meal.foods[0].amount = ServingSize(amount: 200, unit: .g)
        #expect(vm.checkSave(meal) == .differs(saved))
        // Linked and renamed: found by the link, not the name.
        meal.name = "Big Lunch"
        #expect(vm.checkSave(meal) == .differs(saved))
    }

    @Test func replacingASavedMealKeepsItsPlaceAndId() {
        let vm = started()
        let a = vm.addSavedMeal(lunch(vm, name: "A"))!
        _ = vm.addSavedMeal(lunch(vm, name: "B"))
        var changed = lunch(vm, name: "A2", grams: 300)
        changed.savedMealId = a.id
        let replaced = vm.replaceSavedMeal(id: a.id, with: changed)
        #expect(replaced?.id == a.id)
        #expect(vm.savedMeals.map(\.name) == ["B", "A2"])
        #expect(vm.savedMeals[1].foods[0].amount.amount == 300)
        #expect(vm.replaceSavedMeal(id: UUID(), with: changed) == nil, "gone: nothing replaced")
    }

    @Test func savingAsNewNumbersATakenName() {
        let vm = started()
        _ = vm.addSavedMeal(lunch(vm, name: "Lunch"))
        let second = vm.addSavedMeal(lunch(vm, name: "lunch", grams: 200))
        let third = vm.addSavedMeal(lunch(vm, name: "Lunch", grams: 250))
        #expect(second?.name == "lunch 2")
        #expect(third?.name == "Lunch 3")
        let long = String(repeating: "x", count: Validation.maxNameLength)
        _ = vm.addSavedMeal(lunch(vm, name: long))
        let longer = vm.addSavedMeal(lunch(vm, name: long, grams: 99))
        #expect(longer?.name.count == Validation.maxNameLength, "the number fits inside the name limit")
        #expect(longer?.name.hasSuffix(" 2") == true)
    }

    @Test func reUsingASavedMealPlansALinkedCopy() {
        let vm = started()
        let saved = vm.addSavedMeal(lunch(vm))!
        #expect(vm.useSavedMeal(id: saved.id, at: 2))
        let planned = vm.meal(at: 2)
        #expect(planned?.name == "Lunch")
        #expect(planned?.savedMealId == saved.id)
        #expect(planned?.id != saved.id)
        #expect(planned?.foods[0].id != saved.foods[0].id)
        #expect(planned?.totals == saved.totals)
        #expect(vm.checkSave(planned!) == .unchanged(saved), "saving it again changes nothing")
        #expect(!vm.useSavedMeal(id: saved.id, at: 99), "no such slot")
        #expect(!vm.useSavedMeal(id: UUID(), at: 1), "no such saved meal")
        // Changing the plan leaves the saved meal alone.
        var edited = planned!
        edited.foods.removeAll()
        edited.name = "Snack"
        vm.saveMeal(edited, at: 2)
        #expect(vm.savedMeals[0].foods.count == 1)
    }

    @Test func previewSavesInPlaceButNeedsANameAFoodAndItsOwnName() {
        let vm = started()
        let a = vm.addSavedMeal(lunch(vm, name: "A"))!
        _ = vm.addSavedMeal(lunch(vm, name: "B"))
        var edited = a
        edited.foods[0].amount = ServingSize(amount: 400, unit: .g)
        edited.name = " A+ "
        #expect(vm.savedMealProblem(edited) == nil)
        #expect(vm.updateSavedMeal(edited))
        #expect(vm.savedMeals.map(\.name) == ["B", "A+"])
        #expect(vm.savedMeals[1].id == a.id)
        #expect(vm.savedMeals[1].foods[0].amount.amount == 400)

        edited.name = "b"
        #expect(vm.savedMealProblem(edited) != nil, "another saved meal has that name")
        #expect(!vm.updateSavedMeal(edited))
        edited.name = ""
        #expect(vm.savedMealProblem(edited) != nil)
        edited.name = "A"
        edited.foods.removeAll()
        #expect(vm.savedMealProblem(edited) != nil)
        #expect(vm.savedMeals[1].name == "A+", "refusals change nothing")
    }

    @Test func savedMealsReorderAndDeleteAndPersist() {
        let vm = started()
        for name in ["C", "B", "A"] { _ = vm.addSavedMeal(lunch(vm, name: name)) }
        #expect(vm.savedMeals.map(\.name) == ["A", "B", "C"])
        vm.moveSavedMeals(from: IndexSet(integer: 2), to: 0)
        #expect(vm.savedMeals.map(\.name) == ["C", "A", "B"])
        vm.deleteSavedMeals(at: IndexSet(integer: 1))
        #expect(vm.savedMeals.map(\.name) == ["C", "B"])
        #expect(MealPlanViewModel(userDefaults: testDefaults).savedMeals.map(\.name) == ["C", "B"])
    }

    @Test func editingASavedFoodUpdatesSavedMealsToo() {
        let vm = started()
        let saved = vm.addSavedMeal(lunch(vm))!
        var food = vm.food(id: saved.foods[0].foodId)!
        food.name = "Chicken Thigh"
        food.perServing = Macros(calories: 209, protein: 26, carbs: 0, fat: 11)
        vm.updateFood(food)
        #expect(vm.savedMeals[0].foods[0].name == "Chicken Thigh")
        #expect(vm.savedMeals[0].totals.calories == 209 * 1.5)
        #expect(MealPlanViewModel(userDefaults: testDefaults).savedMeals[0].foods[0].name == "Chicken Thigh")
    }

    @Test func mealsPlannedBeforeSavedMealsStillDecode() throws {
        // A plan as stored before `savedMealId` existed.
        let json = #"[{"id":"6E1F4C1E-6F1B-4E4B-9F0A-1C2D3E4F5A6B","name":"Old","foods":[]},null]"#
        let meals = try JSONDecoder().decode([Meal?].self, from: Data(json.utf8))
        #expect(meals[0]?.name == "Old")
        #expect(meals[0]?.savedMealId == nil)
    }

    @Test func unreadableSavedMealsAreReportedAndNeverOverwritten() {
        let garbage = Data("not json".utf8)
        testDefaults.set(garbage, forKey: MealPlanViewModel.savedMealsKey)
        let vm = started()
        #expect(vm.loadError != nil)
        _ = vm.addSavedMeal(lunch(vm))
        #expect(testDefaults.data(forKey: MealPlanViewModel.savedMealsKey) == garbage)
    }

    @Test func coloursFollowTheGoal() {
        let vm = started()
        let target = Macros(calories: 700, protein: 30, carbs: 100, fat: 20)
        let over = Macros(calories: 800, protein: 40, carbs: 120, fat: 25)
        vm.updateInputs { $0.goal = .gain }
        #expect(vm.statuses(total: over, target: target).allSatisfy { $0.meetsGoal })
        vm.updateInputs { $0.goal = .lose }
        #expect(vm.statuses(total: over, target: target).allSatisfy { !$0.meetsGoal })
        vm.updateInputs { $0.goal = .maintain }
        #expect(vm.statuses(total: over, target: target).allSatisfy { !$0.meetsGoal })
        #expect(vm.statuses(total: target, target: target).allSatisfy { $0.meetsGoal })
    }

    // MARK: - Set Meal Targets' Save / Cancel

    @Test func targetEditsAreNotSavedUntilSave() {
        let vm = started()
        let before = vm.targets
        vm.beginTargetsEdit()
        #expect(!vm.targetsEditHasChanges)
        vm.updateInputs { $0.weightLbs = 200 }
        vm.adjustMealTarget(slot: 0, kind: .calories, direction: 1)
        #expect(vm.targetsEditHasChanges)
        #expect(vm.targets?.weightLbs == 200, "changes show at once")
        #expect(MealPlanViewModel(userDefaults: testDefaults).targets == before, "nothing written yet")
        vm.saveTargetsEdit()
        #expect(!vm.isEditingTargets)
        #expect(MealPlanViewModel(userDefaults: testDefaults).targets?.weightLbs == 200)
    }

    @Test func cancellingPutsTargetsAndRemovedMealsBack() {
        let vm = started()
        vm.setMealCount(4)
        vm.saveMeal(lunch(vm, name: "Dinner"), at: 3)
        let targets = vm.targets
        let meals = vm.meals
        vm.beginTargetsEdit()
        vm.updateInputs { $0.goal = .lose; $0.proteinPerLb = 1.5 }
        vm.toggleLock(slot: 1)
        vm.setMealCount(2)
        #expect(vm.meals.count == 2, "the draft drops Meal 4")
        vm.cancelTargetsEdit()
        #expect(vm.targets == targets)
        #expect(vm.meals == meals)
        #expect(vm.meal(at: 3)?.name == "Dinner")
        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.targets == targets && reloaded.meals == meals, "and nothing was written")
    }

    @Test func cancellingAFirstVisitLeavesNoTargets() {
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        vm.beginTargetsEdit()
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: nil)
        #expect(vm.targets != nil)
        #expect(vm.targetsEditHasChanges, "first targets count as a change: Cancel asks")
        vm.cancelTargetsEdit()
        #expect(vm.targets == nil)
        #expect(vm.meals.isEmpty)
        #expect(testDefaults.data(forKey: MealPlanViewModel.targetsKey) == nil)
    }

    @Test func savingAFirstVisitKeepsItsTargets() {
        let vm = MealPlanViewModel(userDefaults: testDefaults)
        vm.beginTargetsEdit()
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: nil)
        vm.saveTargetsEdit()
        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.targets == vm.targets)
        #expect(reloaded.meals.count == vm.targets?.mealCount)
    }

    @Test func beginningTwiceKeepsTheFirstStartingPoint() {
        let vm = started()
        let before = vm.targets
        vm.beginTargetsEdit()
        vm.updateInputs { $0.weightLbs = 180 }
        vm.beginTargetsEdit()
        vm.cancelTargetsEdit()
        #expect(vm.targets == before)
        vm.cancelTargetsEdit()
        #expect(vm.targets == before, "cancel with nothing open does nothing")
    }

    @Test func otherSavesCarryOnWhileTargetsAreOpen() {
        let vm = started()
        vm.beginTargetsEdit()
        _ = vm.createFood(name: "Oats", serving: ServingSize(amount: 40, unit: .g), perServing: .zero)
        _ = vm.addSavedMeal(lunch(vm))
        vm.cancelTargetsEdit()
        let reloaded = MealPlanViewModel(userDefaults: testDefaults)
        #expect(reloaded.library.contains { $0.name == "Oats" })
        #expect(reloaded.savedMeals.count == 1)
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
