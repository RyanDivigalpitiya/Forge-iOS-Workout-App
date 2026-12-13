import Foundation

/// The four numbers every meal-planning screen works in, in the order the
/// screens show them: calories, then grams of protein, carbs and fat.
enum MacroKind: Int, CaseIterable, Identifiable, Codable {
    case calories, protein, carbs, fat

    var id: Int { rawValue }

    /// Column label on the white chips ("Calories").
    var title: String {
        switch self {
        case .calories: return "Calories"
        case .protein: return "Protein"
        case .carbs: return "Carbs"
        case .fat: return "Fat"
        }
    }

    /// Short label on the coloured status chips ("CAL").
    var chipLabel: String {
        switch self {
        case .calories: return "CAL"
        case .protein: return "PROT"
        case .carbs: return "CARB"
        case .fat: return "FAT"
        }
    }

    /// Asset-catalog image for the column's icon.
    var assetName: String {
        switch self {
        case .calories: return "MacroCalories"
        case .protein: return "MacroProtein"
        case .carbs: return "MacroCarbs"
        case .fat: return "MacroFat"
        }
    }

    /// "" for calories, "g" for the three macros.
    var unitSuffix: String { self == .calories ? "" : "g" }

    /// One notch of a meal target (calories move in 5s, grams in 1s).
    var targetNotch: Double { self == .calories ? 5 : 1 }

    /// One tap on a food card's stepper.
    var foodStep: Double { self == .calories ? 10 : 1 }

    /// Calories in one gram: protein and carbs 4, fat 9 (1 for calories).
    var caloriesPerGram: Double {
        switch self {
        case .calories: return 1
        case .protein, .carbs: return 4
        case .fat: return 9
        }
    }

    /// The smallest gap still counted as on target.
    var minimumTolerance: Double { self == .calories ? 20 : 2 }

    /// "3,000", "180g".
    func format(_ value: Double) -> String {
        let n = Int(value.rounded())
        return (self == .calories ? n.formatted(.number.grouping(.automatic)) : String(n)) + unitSuffix
    }

    /// "+50g", "−25" (true minus sign); "0g" / "0" for zero.
    func formatSigned(_ value: Double) -> String {
        let n = Int(value.rounded())
        let sign = n > 0 ? "+" : (n < 0 ? "\u{2212}" : "")
        let magnitude = self == .calories ? abs(n).formatted(.number.grouping(.automatic)) : String(abs(n))
        return sign + magnitude + unitSuffix
    }
}

/// Calories and grams of protein, carbs and fat.
struct Macros: Codable, Equatable, Hashable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    static let zero = Macros(calories: 0, protein: 0, carbs: 0, fat: 0)

    subscript(kind: MacroKind) -> Double {
        get {
            switch kind {
            case .calories: return calories
            case .protein: return protein
            case .carbs: return carbs
            case .fat: return fat
            }
        }
        set {
            switch kind {
            case .calories: calories = newValue
            case .protein: protein = newValue
            case .carbs: carbs = newValue
            case .fat: fat = newValue
            }
        }
    }

    static func + (lhs: Macros, rhs: Macros) -> Macros {
        Macros(calories: lhs.calories + rhs.calories, protein: lhs.protein + rhs.protein,
               carbs: lhs.carbs + rhs.carbs, fat: lhs.fat + rhs.fat)
    }

    static func - (lhs: Macros, rhs: Macros) -> Macros {
        Macros(calories: lhs.calories - rhs.calories, protein: lhs.protein - rhs.protein,
               carbs: lhs.carbs - rhs.carbs, fat: lhs.fat - rhs.fat)
    }

    static func * (lhs: Macros, factor: Double) -> Macros {
        Macros(calories: lhs.calories * factor, protein: lhs.protein * factor,
               carbs: lhs.carbs * factor, fat: lhs.fat * factor)
    }

    /// Each value rounded to a whole number, as the screens show them.
    var rounded: Macros {
        Macros(calories: calories.rounded(), protein: protein.rounded(),
               carbs: carbs.rounded(), fat: fat.rounded())
    }

    /// True when every value is zero.
    var isZero: Bool { MacroKind.allCases.allSatisfy { self[$0] == 0 } }

    static func sum<S: Sequence>(_ items: S) -> Macros where S.Element == Macros {
        items.reduce(.zero, +)
    }
}
