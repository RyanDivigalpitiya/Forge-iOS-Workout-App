import Foundation

/// The unit a food's serving (and a meal's amount of it) is measured in.
/// Units convert within their dimension only: mass (g, oz), volume (ml,
/// cup, tbsp, tsp) or count (piece). Never mass ↔ volume: that needs a
/// density Forge doesn't know.
enum ServingUnit: String, Codable, CaseIterable, Identifiable {
    case g, oz, ml, cup, tbsp, tsp, piece

    enum Dimension { case mass, volume, count }

    var id: String { rawValue }

    var dimension: Dimension {
        switch self {
        case .g, .oz: return .mass
        case .ml, .cup, .tbsp, .tsp: return .volume
        case .piece: return .count
        }
    }

    /// Size of one unit in its dimension's base unit (g, ml, piece).
    var factorToBase: Double {
        switch self {
        case .g, .ml, .piece: return 1
        case .oz: return 28.3495
        case .cup: return 236.588
        case .tbsp: return 14.7868
        case .tsp: return 4.92892
        }
    }

    /// One notch of an amount wheel or −/+ tap.
    var step: Double {
        switch self {
        case .g, .ml: return 5
        case .cup: return 0.25
        case .oz, .tbsp, .tsp, .piece: return 0.5
        }
    }

    /// Largest amount a wheel offers.
    var maxAmount: Double {
        switch self {
        case .g, .ml: return 2000
        case .oz: return 70
        case .cup: return 10
        case .tbsp: return 32
        case .tsp: return 48
        case .piece: return 30
        }
    }

    /// The amount a new food's serving starts at in this unit.
    var defaultAmount: Double { (self == .g || self == .ml) ? 100 : 1 }

    /// Units this one converts to, in display order.
    var compatibleUnits: [ServingUnit] { ServingUnit.allCases.filter { $0.dimension == dimension } }

    /// `amount` of this unit expressed in `other`; nil across dimensions.
    func convert(_ amount: Double, to other: ServingUnit) -> Double? {
        guard other.dimension == dimension else { return nil }
        return amount * factorToBase / other.factorToBase
    }

    /// "cup" / "cups"; other units don't change.
    func label(for amount: Double) -> String {
        let singular = abs(amount - 1) < 0.0001
        switch self {
        case .cup: return singular ? "cup" : "cups"
        case .piece: return singular ? "piece" : "pieces"
        default: return rawValue
        }
    }

    /// Rounds for display: whole numbers in g and ml, two decimals otherwise.
    func displayAmount(_ amount: Double) -> String {
        if self == .g || self == .ml { return String(Int(amount.rounded())) }
        let r = (amount * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}

/// An amount in a unit: a food's serving size, or how much of it goes in a meal.
struct ServingSize: Codable, Equatable, Hashable {
    var amount: Double
    var unit: ServingUnit

    /// "125 g", "0.5 cups", "1 tbsp".
    var display: String {
        let shown = unit.displayAmount(amount)
        return shown + " " + unit.label(for: Double(shown) ?? amount)
    }
}

/// A saved food: what's in one serving of it.
struct Food: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var serving: ServingSize
    var perServing: Macros
    /// Last time it went into a meal; search lists recent foods first.
    var lastUsed: Date?

    init(id: UUID = UUID(), name: String, serving: ServingSize, perServing: Macros, lastUsed: Date? = nil) {
        self.id = id
        self.name = name
        self.serving = serving
        self.perServing = perServing
        self.lastUsed = lastUsed
    }
}

/// A food in a meal: a copy of the saved food (so deleting it from the
/// library leaves meals intact) plus how much of it goes in.
struct MealFood: Identifiable, Codable, Equatable {
    let id: UUID
    /// The library food this came from; Edit Entry updates every copy.
    var foodId: UUID
    var name: String
    var serving: ServingSize
    var perServing: Macros
    var amount: ServingSize

    init(id: UUID = UUID(), food: Food, amount: ServingSize) {
        self.id = id
        self.foodId = food.id
        self.name = food.name
        self.serving = food.serving
        self.perServing = food.perServing
        self.amount = amount
    }

    /// How many servings the amount is (0 when the units can't convert).
    var multiplier: Double {
        guard serving.amount > 0, let inServingUnit = amount.unit.convert(amount.amount, to: serving.unit) else { return 0 }
        return inServingUnit / serving.amount
    }

    var macros: Macros { perServing * multiplier }

    /// Takes the saved food's latest name, serving and macros; keeps the amount
    /// (converted if the serving moved to another unit of the same kind, else
    /// reset to one serving).
    mutating func refresh(from food: Food) {
        name = food.name
        perServing = food.perServing
        if amount.unit.dimension != food.serving.unit.dimension {
            amount = food.serving
        }
        serving = food.serving
    }

    /// One tap on this food's stepper for `kind`: moves that macro by its
    /// step by rescaling the amount, keeping the amount's unit. False (and no
    /// change) when the food has none of that macro, or the amount is already 0.
    @discardableResult
    mutating func step(_ kind: MacroKind, direction: Int) -> Bool {
        let per = perServing[kind]
        guard per > 0, serving.amount > 0 else { return false }
        let current = macros[kind].rounded()
        let target = max(0, current + Double(direction) * kind.foodStep)
        guard target != current else { return false }
        let inServingUnit = target / per * serving.amount
        guard let converted = serving.unit.convert(inServingUnit, to: amount.unit) else { return false }
        amount.amount = converted
        return true
    }
}

/// One meal slot's plan.
struct Meal: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var foods: [MealFood]

    init(id: UUID = UUID(), name: String = "", foods: [MealFood] = []) {
        self.id = id
        self.name = name
        self.foods = foods
    }

    var totals: Macros { Macros.sum(foods.map(\.macros)) }
}
