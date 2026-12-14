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
    /// 0.2 rather than 0.25 so kg mode's 0.1 kg (0.22 lb) fits.
    static let rateRange = 0.2...2.0
    static let rateStep = 0.25
    static let proteinPerLbRange = 0.5...2.0
    static let proteinPerLbStep = 0.1

    init(mealCount: Int, weightLbs: Double, heightCm: Double, goal: WeightGoal,
         ratePerWeekLbs: Double, proteinPerLb: Double, meals: [MealTarget]) {
        self.mealCount = mealCount
        self.weightLbs = weightLbs
        self.heightCm = heightCm
        self.goal = goal
        self.ratePerWeekLbs = ratePerWeekLbs
        self.proteinPerLb = proteinPerLb
        self.meals = meals
    }

    /// Missing keys take defaults, so a field added later never makes stored
    /// targets unreadable. A value of the wrong type still fails.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mealCount = try c.decodeIfPresent(Int.self, forKey: .mealCount) ?? Self.defaultMealCount
        weightLbs = try c.decodeIfPresent(Double.self, forKey: .weightLbs) ?? Self.defaultWeightLbs
        heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm) ?? Self.defaultHeightCm
        goal = try c.decodeIfPresent(WeightGoal.self, forKey: .goal) ?? .maintain
        ratePerWeekLbs = try c.decodeIfPresent(Double.self, forKey: .ratePerWeekLbs) ?? 0.5
        proteinPerLb = try c.decodeIfPresent(Double.self, forKey: .proteinPerLb) ?? 1.0
        meals = try c.decodeIfPresent([MealTarget].self, forKey: .meals) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case mealCount, weightLbs, heightCm, goal, ratePerWeekLbs, proteinPerLb, meals
    }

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
