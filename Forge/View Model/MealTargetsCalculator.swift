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
            let parts = evenSplit(daily[kind] - lockedSum, into: free.count, notch: kind.targetNotch)
            for (i, index) in free.enumerated() { result[index].macros[kind] = parts[i] }
        }
        return result
    }

    /// Changes meal `index` by one notch of `kind`. One unlocked other meal
    /// moves the opposite way: on a raise, the one with the most of that
    /// column; on a cut, the one with the least (ties: the earliest). With no
    /// unlocked other meal the sum stops matching the daily targets.
    static func adjust(_ meals: [MealTarget], index: Int, kind: MacroKind, direction: Int) -> [MealTarget] {
        guard meals.indices.contains(index), direction != 0 else { return meals }
        let notch = kind.targetNotch
        var result = meals
        let current = result[index].macros[kind]
        let updated = max(0, current + Double(direction.signum()) * notch)
        guard updated != current else { return meals }
        result[index].macros[kind] = updated
        let others = result.indices.filter { $0 != index && !result[$0].locked }
        if direction > 0 {
            let donor = others.filter { result[$0].macros[kind] >= notch }
                .max { a, b in
                    let va = result[a].macros[kind], vb = result[b].macros[kind]
                    return va == vb ? a > b : va < vb
                }
            if let donor { result[donor].macros[kind] -= notch }
        } else {
            let taker = others.min { a, b in
                let va = result[a].macros[kind], vb = result[b].macros[kind]
                return va == vb ? a < b : va < vb
            }
            if let taker { result[taker].macros[kind] += notch }
        }
        return result
    }

    /// Meals' sum minus the daily targets, per column. All zero when they match.
    static func mismatch(daily: Macros, meals: [MealTarget]) -> Macros {
        Macros.sum(meals.map(\.macros)) - daily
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
        var onTarget: Bool
    }

    /// On target within 5% of the target, and never stricter than ±20 cal / ±2 g.
    static func status(total: Double, target: Double, kind: MacroKind) -> Status {
        let gap = total.rounded() - target.rounded()
        let tolerance = max(onTargetShare * target, kind.minimumTolerance)
        return Status(gap: Int(gap), onTarget: abs(gap) <= tolerance)
    }
}
