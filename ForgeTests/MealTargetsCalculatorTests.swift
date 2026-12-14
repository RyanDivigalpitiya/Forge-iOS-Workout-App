import Foundation
import Testing
@testable import Forge

/// Covers the meal-plan maths: daily targets from body + goal, the even
/// split across meals, locks and auto-adjust, the "meals don't add up"
/// mismatch, the on-target tolerance, and serving-size conversion.
/// Expected numbers are the ones on the Meal Plans design canvas.
struct MealTargetsCalculatorTests {

    /// 150 lb, 5′8″, gain 1 lb a week, 1.2 g protein per lb, 4 meals.
    private func example(goal: WeightGoal = .gain, rate: Double = 1, weightLbs: Double = 150,
                         heightCm: Double = 68 * 2.54, proteinPerLb: Double = 1.2,
                         mealCount: Int = 4) -> MealTargetsSettings {
        MealTargetsSettings(mealCount: mealCount, weightLbs: weightLbs, heightCm: heightCm,
                            goal: goal, ratePerWeekLbs: rate, proteinPerLb: proteinPerLb, meals: [])
    }

    // MARK: - daily targets

    @Test func dailyTargetsForTheExample() {
        let daily = MealTargetsCalculator.daily(for: example())
        #expect(daily.macros == Macros(calories: 3000, protein: 180, carbs: 383, fat: 83))
        #expect(daily.maintenance == 2500)
        #expect(daily.adjustment == 500)
        #expect(!daily.floored)
    }

    @Test func dailyTargetsWhenLosing() {
        let daily = MealTargetsCalculator.daily(for: example(goal: .lose))
        #expect(daily.macros == Macros(calories: 2000, protein: 180, carbs: 194, fat: 56))
        #expect(daily.adjustment == -500)
    }

    @Test func maintainIgnoresTheRate() {
        let daily = MealTargetsCalculator.daily(for: example(goal: .maintain, rate: 2))
        #expect(daily.macros.calories == 2500)
        #expect(daily.adjustment == 0)
    }

    @Test func caloriesNeverGoBelowTheFloor() {
        let daily = MealTargetsCalculator.daily(for: example(goal: .lose, rate: 2, weightLbs: 100, heightCm: 150))
        #expect(daily.macros.calories == 1500)
        #expect(daily.floored)
    }

    @Test func fatNeverGoesBelowPointThreeGramsPerPound() {
        // 300 lb losing 2 lb a week: 25% of calories is under 0.3 g/lb.
        let daily = MealTargetsCalculator.daily(for: example(goal: .lose, rate: 2, weightLbs: 300, proteinPerLb: 0.5))
        let quarter = (daily.macros.calories * 0.25 / 9).rounded()
        #expect(quarter < 90)
        #expect(daily.macros.fat == 90)
    }

    @Test func proteinAndFatOverTheTargetIsReported() {
        let daily = MealTargetsCalculator.daily(for: example(goal: .lose, rate: 2, weightLbs: 300, proteinPerLb: 1.5))
        #expect(daily.macros.carbs == 0)
        #expect(daily.proteinAndFatExcess == daily.macros.protein * 4 + daily.macros.fat * 9 - daily.macros.calories)
        #expect(daily.proteinAndFatExcess > 0)
        #expect(MealTargetsCalculator.daily(for: example()).proteinAndFatExcess == 0)
    }

    @Test func storedTargetsMissingAFieldStillDecode() throws {
        let json = #"{"mealCount":3,"weightLbs":180,"heightCm":180,"ratePerWeekLbs":1,"proteinPerLb":1,"meals":[]}"#
        let decoded = try JSONDecoder().decode(MealTargetsSettings.self, from: Data(json.utf8))
        #expect(decoded.mealCount == 3)
        #expect(decoded.goal == .maintain)
        let wrongType = #"{"mealCount":"three"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(MealTargetsSettings.self, from: Data(wrongType.utf8)) }
    }

    @Test func carbsNeverGoNegative() {
        let daily = MealTargetsCalculator.daily(for: example(goal: .lose, rate: 2, weightLbs: 120, heightCm: 150, proteinPerLb: 2))
        #expect(daily.macros.carbs >= 0)
    }

    // MARK: - even split

    @Test func evenSplitGivesTheRemainderToTheEarliestMeals() {
        #expect(MealTargetsCalculator.evenSplit(383, into: 4, notch: 1) == [96, 96, 96, 95])
        #expect(MealTargetsCalculator.evenSplit(83, into: 4, notch: 1) == [21, 21, 21, 20])
        #expect(MealTargetsCalculator.evenSplit(3000, into: 4, notch: 5) == [750, 750, 750, 750])
        #expect(MealTargetsCalculator.evenSplit(2990, into: 4, notch: 5) == [750, 750, 745, 745])
    }

    @Test func evenSplitOfNothingIsZeros() {
        #expect(MealTargetsCalculator.evenSplit(-40, into: 3, notch: 1) == [0, 0, 0])
        #expect(MealTargetsCalculator.evenSplit(10, into: 0, notch: 1) == [])
    }

    @Test func resplitWithoutLocksMatchesTheDailyTargets() {
        let daily = MealTargetsCalculator.daily(for: example()).macros
        let meals = MealTargetsCalculator.resplit(daily: daily, meals: Array(repeating: MealTarget(macros: .zero, locked: false), count: 4))
        #expect(meals.map(\.macros.calories) == [750, 750, 750, 750])
        #expect(meals.map(\.macros.protein) == [45, 45, 45, 45])
        #expect(meals.map(\.macros.carbs) == [96, 96, 96, 95])
        #expect(meals.map(\.macros.fat) == [21, 21, 21, 20])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: meals) == .zero)
    }

    @Test func resplitKeepsLockedMeals() {
        let daily = Macros(calories: 3000, protein: 180, carbs: 383, fat: 83)
        let locked = MealTarget(macros: Macros(calories: 1000, protein: 60, carbs: 100, fat: 30), locked: true)
        let free = MealTarget(macros: .zero, locked: false)
        let meals = MealTargetsCalculator.resplit(daily: daily, meals: [locked, free, free, free])
        #expect(meals[0] == locked)
        #expect(meals[1...].map(\.macros.calories) == [670, 665, 665])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: meals) == .zero)
    }

    @Test func resplitWithEveryMealLockedChangesNothing() {
        let daily = Macros(calories: 3000, protein: 180, carbs: 383, fat: 83)
        let meal = MealTarget(macros: Macros(calories: 700, protein: 40, carbs: 90, fat: 20), locked: true)
        let meals = MealTargetsCalculator.resplit(daily: daily, meals: [meal, meal])
        #expect(meals == [meal, meal])
    }

    // MARK: - auto-adjust

    private func evenMeals(locks: [Bool] = [false, false, false, false]) -> (Macros, [MealTarget]) {
        let daily = MealTargetsCalculator.daily(for: example()).macros
        var meals = MealTargetsCalculator.resplit(daily: daily, meals: locks.map { _ in MealTarget(macros: .zero, locked: false) })
        for i in meals.indices { meals[i].locked = locks[i] }
        return (daily, meals)
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    private func close(_ a: Macros, _ b: Macros) -> Bool {
        MacroKind.allCases.allSatisfy { close(a[$0], b[$0]) }
    }

    /// The calories in a meal's protein, carbs and fat, as a share of its
    /// calories: 1 when they agree.
    private func agreement(_ m: Macros) -> Double {
        (m.protein * 4 + m.carbs * 4 + m.fat * 9) / m.calories
    }

    @Test func raisingAMealTakesFromTheLargestUnlockedOther() {
        let (daily, meals) = evenMeals(locks: [true, false, false, false])
        let adjusted = MealTargetsCalculator.adjust(meals, index: 1, kind: .calories, direction: 1, daily: daily)
        #expect(adjusted.map(\.macros.calories) == [750, 755, 745, 750])
        // Meal 2 gave 5 of its 750 cal, and that share of its macros with them.
        #expect(close(adjusted[1].macros, meals[1].macros + meals[2].macros * (5.0 / 750)))
        #expect(close(adjusted[2].macros, meals[2].macros * (745.0 / 750)))
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
    }

    @Test func cuttingAMealsCaloriesCutsItsMacrosInProportion() {
        let (daily, meals) = evenMeals()
        var adjusted = meals
        for _ in 0..<130 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 0, kind: .calories, direction: -1, daily: daily) }
        #expect(adjusted[0].macros.calories == 100)
        #expect(close(adjusted[0].macros, meals[0].macros * (100.0 / 750)))
        #expect(MealTargetsCalculator.displayed(adjusted)[0] == Macros(calories: 100, protein: 6, carbs: 13, fat: 3))
        // The other meals took the 650 cal, with the macros that came with them.
        #expect(adjusted[1...].map(\.macros.calories).reduce(0, +) == 2900)
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
        for meal in adjusted { #expect(abs(agreement(meal.macros) - 1) < 0.02) }
    }

    @Test func loweringAMealGivesToTheSmallestUnlockedOther() {
        let (daily, meals) = evenMeals()
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .carbs, direction: -1, daily: daily)
        #expect(adjusted.map(\.macros.carbs) == [95, 96, 96, 96])
        // The gram of carbs takes its 4 cal with it.
        #expect(adjusted.map(\.macros.calories) == [746, 750, 750, 754])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
    }

    @Test func aGramOfFatCarriesNineCalories() {
        let (daily, meals) = evenMeals()
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .fat, direction: 1, daily: daily)
        #expect(adjusted.map(\.macros.fat) == [22, 20, 21, 20])
        #expect(adjusted.map(\.macros.calories) == [759, 741, 750, 750])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
    }

    @Test func repeatedTapsSpreadAcrossTheOthers() {
        let (daily, meals) = evenMeals()
        var adjusted = meals
        for _ in 0..<3 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 0, kind: .protein, direction: 1, daily: daily) }
        #expect(adjusted.map(\.macros.protein) == [48, 44, 44, 44])
        #expect(adjusted.map(\.macros.calories) == [762, 746, 746, 746])
    }

    @Test func withTheOthersLockedTheMealsStopAddingUp() {
        let meal = Macros(calories: 1000, protein: 60, carbs: 100, fat: 30)
        let daily = meal + meal
        var adjusted = [MealTarget(macros: meal, locked: true), MealTarget(macros: meal, locked: false)]
        for _ in 0..<20 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 1, kind: .calories, direction: -1, daily: daily) }
        #expect(close(adjusted[1].macros, Macros(calories: 900, protein: 54, carbs: 90, fat: 27)))
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == Macros(calories: -100, protein: -6, carbs: -10, fat: -3))
        adjusted = MealTargetsCalculator.adjust(adjusted, index: 1, kind: .protein, direction: 1, daily: daily)
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == Macros(calories: -96, protein: -5, carbs: -10, fat: -3))
    }

    @Test func anEmptyMealTakesTheGiversMix() {
        let daily = Macros(calories: 1000, protein: 50, carbs: 100, fat: 40)
        let meals = [MealTarget(macros: .zero, locked: false), MealTarget(macros: daily, locked: false)]
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .calories, direction: 1, daily: daily)
        #expect(close(adjusted[0].macros, Macros(calories: 5, protein: 0.25, carbs: 0.5, fat: 0.2)))
        #expect(close(adjusted[1].macros, Macros(calories: 995, protein: 49.75, carbs: 99.5, fat: 39.8)))
    }

    @Test func anEmptyMealWithNoGiverGrowsInTheDaysMix() {
        let daily = Macros(calories: 3000, protein: 180, carbs: 383, fat: 83)
        let meals = [MealTarget(macros: .zero, locked: false),
                     MealTarget(macros: Macros(calories: 1000, protein: 60, carbs: 100, fat: 30), locked: true)]
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .calories, direction: 1, daily: daily)
        #expect(close(adjusted[0].macros, daily * (5.0 / 3000)))
        #expect(adjusted[1] == meals[1])
    }

    @Test func aMealNeverGoesBelowZero() {
        let meals = [MealTarget(macros: .zero, locked: false), MealTarget(macros: Macros(calories: 100, protein: 0, carbs: 0, fat: 0), locked: false)]
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .calories, direction: -1, daily: .zero)
        #expect(adjusted == meals)
    }

    @Test func shownTargetsAreWholeNumbersThatAddUp() {
        func meals(_ protein: [Double]) -> [MealTarget] {
            protein.map { MealTarget(macros: Macros(calories: 0, protein: $0, carbs: 0, fat: 0), locked: false) }
        }
        // Plain rounding would show 38 × 4 = 152 against a total of 150.
        #expect(MealTargetsCalculator.displayed(meals([37.5, 37.5, 37.5, 37.5])).map(\.protein) == [38, 38, 37, 37])
        #expect(MealTargetsCalculator.displayed(meals([115.2, 86.4, 86.4, 95])).map(\.protein) == [115, 87, 86, 95])
        #expect(MealTargetsCalculator.displayed(meals([37.999999999, 45.000000001])).map(\.protein) == [38, 45])
        #expect(MealTargetsCalculator.displayed(meals([45, 45, 45, 45])).map(\.protein) == [45, 45, 45, 45])
    }

    @Test func resplitAroundAFractionalLockedMealStillAddsUp() {
        let daily = Macros(calories: 3000, protein: 180, carbs: 383, fat: 83)
        let locked = MealTarget(macros: Macros(calories: 604, protein: 37.6, carbs: 95.25, fat: 20.4), locked: true)
        let free = MealTarget(macros: .zero, locked: false)
        let meals = MealTargetsCalculator.resplit(daily: daily, meals: [locked, free, free, free])
        #expect(meals[1...].map(\.macros.calories) == [801, 800, 795])
        #expect(close(Macros.sum(meals.map(\.macros)), daily))
    }

    @Test func resizingKeepsSurvivingMealsAndTheirLocks() {
        let (daily, meals) = evenMeals(locks: [true, false, false, false])
        let three = MealTargetsCalculator.resized(meals, to: 3, daily: daily)
        #expect(three.count == 3)
        #expect(three[0].locked)
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: three) == .zero)
        let five = MealTargetsCalculator.resized(three, to: 5, daily: daily)
        #expect(five.count == 5)
        #expect(five[0].locked && !five[4].locked)
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: five) == .zero)
    }

    // MARK: - on target

    @Test func onTargetToleranceUsesFivePercentOrTheMinimum() {
        // 5% of 750 = 37.5 cal; minimum 20 cal.
        #expect(MealTargetsCalculator.status(total: 787, target: 750, kind: .calories, goal: .maintain).onTarget)
        #expect(!MealTargetsCalculator.status(total: 790, target: 750, kind: .calories, goal: .maintain).onTarget)
        // 5% of 21 g = 1.05 g; minimum 2 g wins.
        #expect(MealTargetsCalculator.status(total: 19, target: 21, kind: .fat, goal: .maintain).onTarget)
        #expect(!MealTargetsCalculator.status(total: 18, target: 21, kind: .fat, goal: .maintain).onTarget)
        #expect(MealTargetsCalculator.status(total: 89.6, target: 96, kind: .carbs, goal: .maintain).gap == -6)
    }

    /// Green follows the goal: gaining, over is good; losing, under is good;
    /// maintaining, only on target. On target is good for every goal.
    @Test func meetingTheGoalDependsOnWhichWayTheGoalPoints() {
        func meets(_ total: Double, _ goal: WeightGoal) -> Bool {
            MealTargetsCalculator.status(total: total, target: 700, kind: .calories, goal: goal).meetsGoal
        }
        // 5% of 700 = 35 cal either side.
        for goal in WeightGoal.allCases { #expect(meets(700, goal) && meets(730, goal) && meets(670, goal)) }
        #expect(meets(800, .gain))
        #expect(!meets(600, .gain))
        #expect(meets(600, .lose))
        #expect(!meets(800, .lose))
        #expect(!meets(800, .maintain) && !meets(600, .maintain))
        // Over but not on target: the gap and onTarget still say so.
        let over = MealTargetsCalculator.status(total: 800, target: 700, kind: .calories, goal: .gain)
        #expect(over.gap == 100 && !over.onTarget && over.meetsGoal)
    }

    // MARK: - servings

    @Test func unitConversion() {
        #expect(abs(ServingUnit.g.convert(150, to: .oz)! - 5.291) < 0.001)
        #expect(abs(ServingUnit.tbsp.convert(2, to: .tsp)! - 6) < 0.001)
        // US customary: cup 236.588 ml = 16 tbsp = 48 tsp.
        #expect(ServingUnit.cup.convert(1, to: .ml) == 236.588)
        #expect(abs(ServingUnit.cup.convert(1, to: .tbsp)! - 16) < 0.001)
        #expect(abs(ServingUnit.tbsp.convert(2, to: .cup)! - 0.125) < 0.001)
        #expect(ServingUnit.g.convert(100, to: .cup) == nil)
        #expect(ServingUnit.piece.compatibleUnits == [.piece])
        #expect(ServingUnit.cup.compatibleUnits == [.ml, .cup, .tbsp, .tsp])
    }

    @Test func amountFormatting() {
        #expect(ServingSize(amount: 125.4, unit: .g).display == "125 g")
        #expect(ServingSize(amount: 0.5, unit: .cup).display == "0.5 cups")
        #expect(ServingSize(amount: 1, unit: .cup).display == "1 cup")
        #expect(ServingSize(amount: 2.125, unit: .tbsp).display == "2.13 tbsp")
        #expect(ServingSize(amount: 1, unit: .piece).display == "1 piece")
    }

    private var chicken: Food {
        Food(name: "Chicken Breast", serving: ServingSize(amount: 100, unit: .g),
             perServing: Macros(calories: 165, protein: 31, carbs: 0, fat: 4))
    }

    @Test func mealFoodMacrosScaleWithTheAmount() {
        let item = MealFood(food: chicken, amount: ServingSize(amount: 150, unit: .g))
        #expect(item.macros == Macros(calories: 247.5, protein: 46.5, carbs: 0, fat: 6))
        let inOunces = MealFood(food: chicken, amount: ServingSize(amount: 1, unit: .oz))
        #expect(abs(inOunces.macros.calories - 46.776) < 0.01)
    }

    @Test func aServingWheelListsEveryNotchAndTheCurrentAmount() {
        let cups = ServingUnit.cup.wheelOptions(including: 1)
        #expect(cups.first == 10 && cups.last == 0.25)
        #expect(cups.filter { $0 == 1 }.count == 1)
        // An amount between notches is listed in its place.
        let grams = ServingUnit.g.wheelOptions(including: 137.3)
        #expect(grams.contains(137.3))
        #expect(grams == grams.sorted(by: >))
        // A hair off a notch stands in for that notch rather than beside it.
        let tsp = ServingUnit.tsp.wheelOptions(including: 3.500009)
        #expect(tsp.contains(3.500009) && !tsp.contains(3.5))
    }

    @Test func changingAServingsUnitKeepsAboutTheSameAmount() {
        #expect(ServingSize(amount: 1, unit: .cup).converted(to: .ml) == ServingSize(amount: 235, unit: .ml))
        #expect(ServingSize(amount: 235, unit: .ml).converted(to: .cup) == ServingSize(amount: 1, unit: .cup))
        #expect(ServingSize(amount: 0.5, unit: .cup).converted(to: .tbsp) == ServingSize(amount: 8, unit: .tbsp))
        #expect(ServingSize(amount: 100, unit: .g).converted(to: .oz) == ServingSize(amount: 3.5, unit: .oz))
        // Never below one notch, and never across kinds of unit.
        #expect(ServingSize(amount: 1, unit: .tsp).converted(to: .cup) == ServingSize(amount: 0.25, unit: .cup))
        #expect(ServingSize(amount: 2, unit: .piece).converted(to: .g) == ServingSize(amount: 2, unit: .piece))
    }

    // MARK: - gram weights (database foods)

    /// Health Canada's raw egg: 152 cal per 100 g, 1 large egg 52.61 g, 1 ml 1.02705 g.
    private var egg: Food {
        Food(name: "Egg", serving: ServingSize(amount: 100, unit: .g),
             perServing: Macros(calories: 152, protein: 12.268, carbs: 0.793, fat: 10.608),
             weights: GramWeights(perPiece: 52.61, pieceName: "large egg", perMl: 1.02705, volumeForm: ""),
             source: FoodSource(database: .canadianNutrientFile, code: "125"))
    }

    @Test func gramWeightsConvertAcrossWeightVolumeAndPieces() {
        let w = egg.weights
        #expect(abs(ServingUnit.g.convert(100, to: .piece, weights: w)! - 100 / 52.61) < 0.0001)
        #expect(abs(ServingUnit.piece.convert(2, to: .g, weights: w)! - 105.22) < 0.0001)
        #expect(abs(ServingUnit.cup.convert(1, to: .g, weights: w)! - 236.588 * 1.02705) < 0.0001)
        #expect(abs(ServingUnit.piece.convert(1, to: .ml, weights: w)! - 52.61 / 1.02705) < 0.0001)
        // Within a dimension the weights aren't needed; with none, never across.
        #expect(ServingUnit.cup.convert(1, to: .ml, weights: w) == 236.588)
        #expect(ServingUnit.g.convert(100, to: .piece, weights: nil) == nil)
        // Only the weights a food has: pieces but no volume.
        let piecesOnly = GramWeights(perPiece: 172, pieceName: "breast")
        #expect(ServingUnit.g.compatibleUnits(weights: piecesOnly) == [.g, .oz, .piece])
        #expect(ServingUnit.g.convert(100, to: .cup, weights: piecesOnly) == nil)
        #expect(egg.units == ServingUnit.allCases)
        #expect(chicken.units == [.g, .oz])
    }

    @Test func aDatabaseFoodsMealAmountWorksInAnyOfItsUnits() {
        let twoEggs = MealFood(food: egg, amount: ServingSize(amount: 2, unit: .piece))
        #expect(abs(twoEggs.macros.calories - 152 * 1.0522) < 0.0001)
        let aCup = MealFood(food: egg, amount: ServingSize(amount: 1, unit: .cup))
        #expect(abs(aCup.macros.protein - 12.268 * 2.36588 * 1.02705) < 0.0001)
        #expect(ServingSize(amount: 100, unit: .g).converted(to: .piece, weights: egg.weights)
                == ServingSize(amount: 2, unit: .piece))
        #expect(egg.startingAmount == ServingSize(amount: 100, unit: .g), "grams first, not pieces")
        #expect(chicken.startingAmount == chicken.serving)
        // A food saved in ounces starts in grams too, on a 5 g notch (6 oz = 170.1 g).
        let ounces = Food(name: "Steak", serving: ServingSize(amount: 6, unit: .oz), perServing: .zero)
        #expect(ounces.startingAmount == ServingSize(amount: 170, unit: .g))
        // One that can't be weighed starts at its serving.
        let scoop = Food(name: "Whey", serving: ServingSize(amount: 1, unit: .piece), perServing: .zero)
        #expect(scoop.startingAmount == scoop.serving)
        let cup = Food(name: "Rice", serving: ServingSize(amount: 1, unit: .cup), perServing: .zero)
        #expect(cup.startingAmount == cup.serving)
    }

    @Test func refreshingAMealCopyKeepsAnAmountTheFoodStillConvertsTo() {
        var item = MealFood(food: egg, amount: ServingSize(amount: 3, unit: .piece))
        var edited = egg
        edited.perServing.calories = 150
        item.refresh(from: edited)
        #expect(item.amount == ServingSize(amount: 3, unit: .piece))
        #expect(abs(item.macros.calories - 150 * 3 * 0.5261) < 0.0001)
        // Without its piece weight, a piece amount resets to the serving.
        edited.weights?.perPiece = nil
        item.refresh(from: edited)
        #expect(item.amount == ServingSize(amount: 100, unit: .g))
    }

    @Test func gramWeightCaptions() {
        let w = egg.weights!
        #expect(w.caption(for: .piece) == "1 piece = 1 large egg, 53 g")
        #expect(w.caption(for: .cup) == "1 cup = 243 g")
        #expect(w.caption(for: .tsp) == "1 tsp = 5.1 g")
        #expect(w.caption(for: .g) == nil)
        let banana = GramWeights(perMl: 0.63401, volumeForm: "slices")
        #expect(banana.caption(for: .cup) == "1 cup (slices) = 150 g")
        #expect(banana.caption(for: .piece) == nil)
    }

    @Test func foodsSavedBeforeGramWeightsStillDecode() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Rice","serving":{"amount":1,"unit":"cup"},"perServing":{"calories":205,"protein":4,"carbs":45,"fat":0}}"#
        let food = try JSONDecoder().decode(Food.self, from: Data(old.utf8))
        #expect(food.weights == nil && food.source == nil)
        let egg = self.egg
        let roundTrip = try JSONDecoder().decode(Food.self, from: JSONEncoder().encode(egg))
        #expect(roundTrip == egg)
        let item = MealFood(food: egg, amount: ServingSize(amount: 2, unit: .piece))
        #expect(try JSONDecoder().decode(MealFood.self, from: JSONEncoder().encode(item)) == item)
    }

}
