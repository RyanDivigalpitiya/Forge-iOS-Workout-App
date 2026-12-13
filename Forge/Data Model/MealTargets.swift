import Foundation

/// Step 2 of Set Meal Targets.
enum WeightGoal: String, Codable, CaseIterable, Identifiable {
    case lose, maintain, gain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lose: return "Lose"
        case .maintain: return "Maintain"
        case .gain: return "Gain"
        }
    }

    /// −1, 0 or +1: which way the weekly rate moves the calories.
    var sign: Double {
        switch self {
        case .lose: return -1
        case .maintain: return 0
        case .gain: return 1
        }
    }
}

/// One meal's share of the daily targets. A locked meal is never moved
/// by auto-adjust; it can still be changed by hand.
struct MealTarget: Codable, Equatable {
    var macros: Macros
    var locked: Bool
}

/// Everything Set Meal Targets edits. Weight is stored in lb and height in
/// cm whatever the display unit, like the rest of Forge.
struct MealTargetsSettings: Codable, Equatable {
    var mealCount: Int
    var weightLbs: Double
    var heightCm: Double
    var goal: WeightGoal
    var ratePerWeekLbs: Double
    var proteinPerLb: Double
    /// One per meal, `mealCount` long.
    var meals: [MealTarget]

    static let mealCountRange = 1...15
    static let weightLbsRange = 50.0...500.0
    /// 4′0″ to 8′0″.
    static let heightCmRange = (48 * 2.54)...(96 * 2.54)
    static let rateRange = 0.25...2.0
    static let rateStep = 0.25
    static let proteinPerLbRange = 0.5...2.0
    static let proteinPerLbStep = 0.1

    static let defaultWeightLbs = 170.0
    /// 5′9″.
    static let defaultHeightCm = 69 * 2.54
    static let defaultMealCount = 4

    /// First-visit values: body from Body Weight when known, maintain, 1 g/lb.
    static func starting(weightLbs: Double?, heightCm: Double?) -> MealTargetsSettings {
        let weight = (weightLbs ?? defaultWeightLbs).clamped(to: weightLbsRange).rounded()
        let height = (heightCm ?? defaultHeightCm).clamped(to: heightCmRange)
        var settings = MealTargetsSettings(mealCount: defaultMealCount, weightLbs: weight, heightCm: height,
                                           goal: .maintain, ratePerWeekLbs: 0.5, proteinPerLb: 1.0, meals: [])
        settings.meals = MealTargetsCalculator.resized([], to: defaultMealCount,
                                                       daily: MealTargetsCalculator.daily(for: settings).macros)
        return settings
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
