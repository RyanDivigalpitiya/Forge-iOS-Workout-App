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

    @Test func raisingAMealTakesFromTheLargestUnlockedOther() {
        let (daily, meals) = evenMeals(locks: [true, false, false, false])
        let adjusted = MealTargetsCalculator.adjust(meals, index: 1, kind: .calories, direction: 1)
        #expect(adjusted.map(\.macros.calories) == [750, 755, 745, 750])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
    }

    @Test func loweringAMealGivesToTheSmallestUnlockedOther() {
        let (daily, meals) = evenMeals()
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .carbs, direction: -1)
        #expect(adjusted.map(\.macros.carbs) == [95, 96, 96, 96])
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == .zero)
    }

    @Test func repeatedTapsSpreadAcrossTheOthers() {
        let (_, meals) = evenMeals()
        var adjusted = meals
        for _ in 0..<3 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 0, kind: .protein, direction: 1) }
        #expect(adjusted.map(\.macros.protein) == [48, 44, 44, 44])
    }

    @Test func withTheOthersLockedTheMealsStopAddingUp() {
        let (daily, meals) = evenMeals(locks: [true, true, true, false])
        var adjusted = meals
        for _ in 0..<5 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 3, kind: .calories, direction: -1) }
        for _ in 0..<50 { adjusted = MealTargetsCalculator.adjust(adjusted, index: 3, kind: .protein, direction: 1) }
        #expect(adjusted[3].macros.calories == 725)
        #expect(adjusted[3].macros.protein == 95)
        #expect(MealTargetsCalculator.mismatch(daily: daily, meals: adjusted) == Macros(calories: -25, protein: 50, carbs: 0, fat: 0))
    }

    @Test func aMealNeverGoesBelowZero() {
        let meals = [MealTarget(macros: .zero, locked: false), MealTarget(macros: Macros(calories: 100, protein: 0, carbs: 0, fat: 0), locked: false)]
        let adjusted = MealTargetsCalculator.adjust(meals, index: 0, kind: .calories, direction: -1)
        #expect(adjusted == meals)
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
        #expect(MealTargetsCalculator.status(total: 787, target: 750, kind: .calories).onTarget)
        #expect(!MealTargetsCalculator.status(total: 790, target: 750, kind: .calories).onTarget)
        // 5% of 21 g = 1.05 g; minimum 2 g wins.
        #expect(MealTargetsCalculator.status(total: 19, target: 21, kind: .fat).onTarget)
        #expect(!MealTargetsCalculator.status(total: 18, target: 21, kind: .fat).onTarget)
        #expect(MealTargetsCalculator.status(total: 89.6, target: 96, kind: .carbs).gap == -6)
    }

    // MARK: - servings

    @Test func unitConversion() {
        #expect(abs(ServingUnit.g.convert(150, to: .oz)! - 5.291) < 0.001)
        #expect(abs(ServingUnit.tbsp.convert(2, to: .tsp)! - 6) < 0.001)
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

    @Test func steppingAMacroScalesTheAmountInItsOwnUnit() {
        var rice = MealFood(food: Food(name: "Rice", serving: ServingSize(amount: 1, unit: .cup),
                                       perServing: Macros(calories: 205, protein: 4, carbs: 45, fat: 0)),
                            amount: ServingSize(amount: 2, unit: .cup))
        let moved = rice.step(.carbs, direction: 1)
        #expect(moved)
        #expect(rice.macros.carbs.rounded() == 91)
        #expect(rice.amount.unit == .cup)
        let fatMoved = rice.step(.fat, direction: 1)
        #expect(!fatMoved, "a food with no fat has an inert fat stepper")
        var none = rice
        none.amount.amount = 0
        let belowZero = none.step(.carbs, direction: -1)
        #expect(!belowZero)
    }
}
