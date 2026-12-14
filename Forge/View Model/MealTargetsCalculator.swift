import Foundation

/// The meal-plan maths, with no UI: daily targets from body and goal, the
/// even split across meals, locks and auto-adjust, and the on-target test.
/// Every screen goes through here so the numbers always agree.
enum MealTargetsCalculator {

    // Assumptions with no input yet (see meal-plans-plan.md, decision 2).
    static let assumedAge = 30.0
    static let activityFactor = 1.55
    /// ≈3,500 cal per lb, spread over 7 days.
    static let caloriesPerDayPerWeeklyPound = 500.0
    static let calorieFloor = 1500.0
    static let fatShareOfCalories = 0.25
    static let fatFloorPerLb = 0.3
    static let onTargetShare = 0.05

    static let lbsPerKg = 2.20462

    struct Daily: Equatable {
        var macros: Macros
        /// Maintenance calories, rounded to 10.
        var maintenance: Double
        /// Calories added (gain) or taken away (lose) for the weekly rate.
        var adjustment: Double
        /// True when the goal asked for less than the floor.
        var floored: Bool
        /// Calories by which protein and fat alone exceed the target (carbs
        /// are then 0 and the macros add up to more than the calories); 0 normally.
        var proteinAndFatExcess: Double = 0
    }

    /// Mifflin–St Jeor for a man, × activity, ± the weekly goal; protein per lb,
    /// fat a quarter of calories (never under 0.3 g/lb), carbs the rest.
    static func daily(for s: MealTargetsSettings) -> Daily {
        let kg = s.weightLbs / lbsPerKg
        let bmr = 10 * kg + 6.25 * s.heightCm - 5 * assumedAge + 5
        let tdee = bmr * activityFactor
        let adjustment = s.goal.sign * s.ratePerWeekLbs * caloriesPerDayPerWeeklyPound
        var calories = ((tdee + adjustment) / 10).rounded() * 10
        let floored = calories < calorieFloor
        if floored { calories = calorieFloor }
        let protein = (s.proteinPerLb * s.weightLbs).rounded()
        let fat = max((calories * fatShareOfCalories / 9).rounded(), (fatFloorPerLb * s.weightLbs).rounded())
        let left = calories - protein * 4 - fat * 9
        let carbs = max(0, (left / 4).rounded())
        return Daily(macros: Macros(calories: calories, protein: protein, carbs: carbs, fat: fat),
                     maintenance: (tdee / 10).rounded() * 10,
                     adjustment: adjustment,
                     floored: floored,
                     proteinAndFatExcess: max(0, -left))
    }

    /// Splits `total` into `n` parts in whole notches; leftover notches go to
    /// the earliest parts. A negative total splits as zero.
    static func evenSplit(_ total: Double, into n: Int, notch: Double) -> [Double] {
        guard n > 0 else { return [] }
        let units = Int((max(0, total) / notch).rounded())
        let base = units / n
        let extra = units - base * n
        return (0..<n).map { Double(base + ($0 < extra ? 1 : 0)) * notch }
    }

    /// Locked meals keep their values; the unlocked ones share what's left of
    /// each column evenly.
    static func resplit(daily: Macros, meals: [MealTarget]) -> [MealTarget] {
        var result = meals
        let free = meals.indices.filter { !meals[$0].locked }
        guard !free.isEmpty else { return result }
        for kind in MacroKind.allCases {
            let lockedSum = meals.filter(\.locked).reduce(0) { $0 + $1.macros[kind] }
            let left = daily[kind] - lockedSum
            var parts = evenSplit(left, into: free.count, notch: kind.targetNotch)
            // A locked meal can hold a fraction of a gram, or calories off the
            // 5s: whole notches then miss by a sliver. The first unlocked meal
            // takes it, so the column still adds up exactly.
            let sliver = left - parts.reduce(0, +)
            if left > 0, parts[0] + sliver >= 0 { parts[0] += sliver }
            for (i, index) in free.enumerated() { result[index].macros[kind] = parts[i] }
        }
        return result
    }

    /// Changes meal `index` by one notch of `kind`, keeping the meal's
    /// calories and macros together:
    /// - Calories: protein, carbs and fat move with them, in the mix of the
    ///   meal they come from. A raise takes a slice of the meal that gives it;
    ///   a cut gives away a slice of this one, so cutting a meal to a third
    ///   cuts each of its macros to a third.
    /// - Protein, carbs or fat: the meal's calories move by that gram's
    ///   calories (4, 4 or 9).
    /// One unlocked other meal moves the opposite way by the same amounts: on
    /// a raise, the one with the most of that column; on a cut, the one with
    /// the least (ties: the earliest). With no unlocked other meal this one
    /// changes alone (a calorie raise grows it in its own mix, or the day's
    /// when it is empty) and the sum stops matching the daily targets.
    ///
    /// Targets are kept unrounded: a 5 cal slice carries a fraction of a gram,
    /// and rounding every notch would leave the small macros stuck while the
    /// large ones drift. `displayed` rounds them for the screens.
    static func adjust(_ meals: [MealTarget], index: Int, kind: MacroKind, direction: Int,
                       daily: Macros) -> [MealTarget] {
        guard meals.indices.contains(index), direction != 0 else { return meals }
        let notch = kind.targetNotch
        var result = meals
        let others = result.indices.filter { $0 != index && !result[$0].locked }
        if direction > 0 {
            let donor = others.filter { result[$0].macros[kind] >= notch }
                .max { a, b in
                    let va = result[a].macros[kind], vb = result[b].macros[kind]
                    return va == vb ? a > b : va < vb
                }
            let moved: Macros
            if let donor {
                moved = slice(of: result[donor].macros, kind: kind, amount: notch)
                result[donor].macros = (result[donor].macros - moved).atLeastZero
            } else {
                moved = growth(of: result[index].macros, kind: kind, amount: notch, daily: daily)
            }
            result[index].macros = result[index].macros + moved
        } else {
            let amount = min(notch, result[index].macros[kind])
            guard amount > 0 else { return meals }
            let moved = slice(of: result[index].macros, kind: kind, amount: amount)
            result[index].macros = (result[index].macros - moved).atLeastZero
            let taker = others.min { a, b in
                let va = result[a].macros[kind], vb = result[b].macros[kind]
                return va == vb ? a < b : va < vb
            }
            if let taker { result[taker].macros = result[taker].macros + moved }
        }
        return result
    }

    /// What leaves a meal when `amount` of `kind` is taken from it: for
    /// calories, that share of everything in it; for a macro, those grams and
    /// their calories (never more calories than the meal has).
    static func slice(of meal: Macros, kind: MacroKind, amount: Double) -> Macros {
        if kind == .calories {
            guard meal.calories > 0 else { return .zero }
            return meal * (min(amount, meal.calories) / meal.calories)
        }
        var part = Macros.zero
        part[kind] = amount
        part.calories = min(meal.calories, amount * kind.caloriesPerGram)
        return part
    }

    /// What a meal gains when no unlocked meal can give it: a macro brings
    /// its calories; calories grow the meal in its own mix, or the day's
    /// when the meal is empty.
    private static func growth(of meal: Macros, kind: MacroKind, amount: Double, daily: Macros) -> Macros {
        if kind != .calories {
            var part = Macros.zero
            part[kind] = amount
            part.calories = amount * kind.caloriesPerGram
            return part
        }
        let mix = meal.calories > 0 ? meal : daily
        guard mix.calories > 0 else { return Macros(calories: amount, protein: 0, carbs: 0, fat: 0) }
        return mix * (amount / mix.calories)
    }

    /// Meal targets as the screens show them: whole numbers that add up.
    /// Each column is rounded by largest remainder (ties: the earliest meal),
    /// so the shown meals always sum to the shown total, and a shown value is
    /// never more than 1 from the stored one.
    static func displayed(_ meals: [MealTarget]) -> [Macros] {
        var shown = Array(repeating: Macros.zero, count: meals.count)
        for kind in MacroKind.allCases {
            // Six decimals first, so 37.9999999 counts as 38.
            let values = meals.map { (max(0, $0.macros[kind]) * 1_000_000).rounded() / 1_000_000 }
            let floors = values.map { $0.rounded(.down) }
            var extra = Int(values.reduce(0, +).rounded() - floors.reduce(0, +))
            let byFraction = values.indices.sorted { a, b in
                let fa = values[a] - floors[a], fb = values[b] - floors[b]
                return fa == fb ? a < b : fa > fb
            }
            for i in values.indices { shown[i][kind] = floors[i] }
            for i in byFraction where extra > 0 && values[i] > floors[i] {
                shown[i][kind] += 1
                extra -= 1
            }
        }
        return shown
    }

    /// Meals' sum minus the daily targets, per column, in whole numbers as
    /// the screens show them. All zero when they match.
    static func mismatch(daily: Macros, meals: [MealTarget]) -> Macros {
        (Macros.sum(meals.map(\.macros)) - daily).rounded
    }

    /// Drops meals past `count` or appends unlocked ones, then re-splits.
    static func resized(_ meals: [MealTarget], to count: Int, daily: Macros) -> [MealTarget] {
        var result = Array(meals.prefix(count))
        while result.count < count { result.append(MealTarget(macros: .zero, locked: false)) }
        return resplit(daily: daily, meals: result)
    }

    struct Status: Equatable {
        /// Rounded total minus target.
        var gap: Int
        /// Within the tolerance of the target.
        var onTarget: Bool
        /// What the colours show (green): on target, or past it the way the
        /// weight goal wants (Ryan, 2026-12-13): over when gaining, under
        /// when losing. Maintaining, only on target counts.
        var meetsGoal: Bool
    }

    /// On target within 5% of the target, and never stricter than ±20 cal / ±2 g.
    /// Every column follows the goal the same way, protein included.
    static func status(total: Double, target: Double, kind: MacroKind, goal: WeightGoal) -> Status {
        let gap = total.rounded() - target.rounded()
        let tolerance = max(onTargetShare * target, kind.minimumTolerance)
        let onTarget = abs(gap) <= tolerance
        let meetsGoal: Bool
        switch goal {
        case .maintain: meetsGoal = onTarget
        case .gain: meetsGoal = onTarget || gap > 0
        case .lose: meetsGoal = onTarget || gap < 0
        }
        return Status(gap: Int(gap), onTarget: onTarget, meetsGoal: meetsGoal)
    }

    /// The four columns' statuses (index = `MacroKind.rawValue`).
    static func statuses(total: Macros, target: Macros, goal: WeightGoal) -> [Status] {
        MacroKind.allCases.map { status(total: total[$0], target: target[$0], kind: $0, goal: goal) }
    }
}

private extension Macros {
    /// Floating-point dust below zero (after taking a meal's whole share) is zero.
    var atLeastZero: Macros {
        Macros(calories: max(0, calories), protein: max(0, protein), carbs: max(0, carbs), fat: max(0, fat))
    }
}
