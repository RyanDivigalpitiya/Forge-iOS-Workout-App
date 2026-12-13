import Foundation

/// The unit a food's serving (and a meal's amount of it) is measured in.
/// Units convert within their dimension: mass (g, oz), volume (ml, cup,
/// tbsp, tsp) or count (piece). Across dimensions only for a food that
/// carries `GramWeights` (a food from Health Canada's list): grams per piece
/// or per ml are what a mass ↔ volume ↔ count conversion needs.
/// Volumes are US customary (Ryan, 2026-12-13): cup 236.588 ml, tbsp
/// 14.7868 ml, tsp 4.92892 ml. Health Canada's measures are in ml, so a
/// "250 ml" serving is a little over a cup here.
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

    /// Units a food measured in this unit can be measured in: this unit's own
    /// dimension, plus mass, volume or count where `weights` give grams for them.
    func compatibleUnits(weights: GramWeights?) -> [ServingUnit] {
        ServingUnit.allCases.filter { convert(1, to: $0, weights: weights) != nil }
    }

    /// `amount` of this unit expressed in `other`; nil across dimensions.
    func convert(_ amount: Double, to other: ServingUnit) -> Double? {
        guard other.dimension == dimension else { return nil }
        return amount * factorToBase / other.factorToBase
    }

    /// `amount` of this unit expressed in `other`, through grams when the
    /// dimensions differ; nil when `weights` don't cover both.
    func convert(_ amount: Double, to other: ServingUnit, weights: GramWeights?) -> Double? {
        if let same = convert(amount, to: other) { return same }
        guard let weights, let grams = weights.grams(amount, self), let perUnit = weights.grams(1, other),
              perUnit > 0 else { return nil }
        return grams / perUnit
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

    /// An amount wheel's rows, largest first: every notch from `maxAmount`
    /// down to one step. A wheel needs its selection among its rows, so
    /// `current` stands in for the notch it is a hair off (3.500009 tsp), or
    /// is added between notches (an amount set before the editor had a wheel).
    func wheelOptions(including current: Double) -> [Double] {
        var values = Array(stride(from: maxAmount, through: step, by: -step))
        if let near = values.firstIndex(where: { abs($0 - current) < 0.0001 }) {
            values[near] = current
        } else {
            values.append(current)
            values.sort(by: >)
        }
        return values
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

    /// About the same quantity in `other`, on that unit's nearest notch
    /// (1 cup → 235 ml, 100 g of egg → 2 pieces); unchanged when the units
    /// don't convert.
    func converted(to other: ServingUnit, weights: GramWeights? = nil) -> ServingSize {
        guard let exact = unit.convert(amount, to: other, weights: weights) else { return self }
        let snapped = (exact / other.step).rounded() * other.step
        return ServingSize(amount: snapped.clamped(to: other.step...other.maxAmount), unit: other)
    }
}

/// How much one piece and one millilitre of a food weigh, so it can be
/// measured by weight, volume or count alike. Only foods from a database
/// have them (Health Canada lists "1 large egg" = 52.61 g, "250 ml" of
/// cooked rice = 166.948 g); a food made in New Entry has none.
struct GramWeights: Codable, Equatable, Hashable {
    /// Grams in one piece, and what a piece is ("large egg", "breast").
    var perPiece: Double?
    var pieceName: String?
    /// Grams in one ml, and the form the volume is measured in ("slices",
    /// "chopped or diced"); nil or empty when it is the food as is.
    var perMl: Double?
    var volumeForm: String?

    init(perPiece: Double? = nil, pieceName: String? = nil, perMl: Double? = nil, volumeForm: String? = nil) {
        self.perPiece = perPiece
        self.pieceName = pieceName
        self.perMl = perMl
        self.volumeForm = volumeForm
    }

    /// Grams in `amount` of `unit`; nil when this food has no weight for it.
    func grams(_ amount: Double, _ unit: ServingUnit) -> Double? {
        switch unit.dimension {
        case .mass: return amount * unit.factorToBase
        case .volume: return perMl.map { amount * unit.factorToBase * $0 }
        case .count: return perPiece.map { amount * $0 }
        }
    }

    /// "1 piece = 1 large egg, 53 g" / "1 cup (slices) = 159 g"; nil when
    /// the unit has no weight or is itself a weight.
    func caption(for unit: ServingUnit) -> String? {
        switch unit.dimension {
        case .mass:
            return nil
        case .count:
            guard let perPiece else { return nil }
            let what = pieceName.map { "1 \($0)" } ?? "1 piece"
            return "1 piece = \(what), \(Self.gramsText(perPiece))"
        case .volume:
            guard let perMl else { return nil }
            let form = (volumeForm?.isEmpty == false) ? " (\(volumeForm!))" : ""
            return "1 \(unit.label(for: 1))\(form) = \(Self.gramsText(unit.factorToBase * perMl))"
        }
    }

    private static func gramsText(_ grams: Double) -> String {
        grams < 10 ? String(format: "%.1f g", grams) : "\(Int(grams.rounded())) g"
    }
}

/// Where a saved food's numbers came from, when not typed in New Entry.
struct FoodSource: Codable, Equatable, Hashable {
    enum Database: String, Codable { case canadianNutrientFile }

    var database: Database
    /// The food's code in that database (CNF Food_Code, e.g. "842").
    var code: String
    /// Calories or macros changed in Edit Entry since it was added: shown as
    /// "based on" the source, no longer the source's own values.
    var edited: Bool = false

    /// Who publishes the database: "Health Canada".
    var publisher: String {
        switch database {
        case .canadianNutrientFile: return "Health Canada"
        }
    }

    /// "Health Canada" / "Based on Health Canada".
    var label: String { edited ? "Based on \(publisher)" : publisher }
}

/// A saved food: what's in one serving of it.
struct Food: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var serving: ServingSize
    var perServing: Macros
    /// Last time it went into a meal; search lists recent foods first.
    var lastUsed: Date?
    /// Grams per piece / per ml, so it can be measured across units (database foods).
    var weights: GramWeights?
    /// Where its numbers came from (database foods).
    var source: FoodSource?

    init(id: UUID = UUID(), name: String, serving: ServingSize, perServing: Macros, lastUsed: Date? = nil,
         weights: GramWeights? = nil, source: FoodSource? = nil) {
        self.id = id
        self.name = name
        self.serving = serving
        self.perServing = perServing
        self.lastUsed = lastUsed
        self.weights = weights
        self.source = source
    }

    /// Units it can be measured in, in display order.
    var units: [ServingUnit] { serving.unit.compatibleUnits(weights: weights) }

    /// How much to offer first when it goes into a meal: one piece when it has
    /// a weight per piece (an egg, a chicken breast), else its serving.
    var startingAmount: ServingSize {
        weights?.perPiece != nil ? ServingSize(amount: 1, unit: .piece) : serving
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
    var weights: GramWeights?
    var source: FoodSource?

    init(id: UUID = UUID(), food: Food, amount: ServingSize) {
        self.id = id
        self.foodId = food.id
        self.name = food.name
        self.serving = food.serving
        self.perServing = food.perServing
        self.amount = amount
        self.weights = food.weights
        self.source = food.source
    }

    /// How many servings the amount is (0 when the units can't convert).
    var multiplier: Double {
        guard serving.amount > 0,
              let inServingUnit = amount.unit.convert(amount.amount, to: serving.unit, weights: weights) else { return 0 }
        return inServingUnit / serving.amount
    }

    var macros: Macros { perServing * multiplier }

    /// Units the amount can be set in, in display order.
    var units: [ServingUnit] { serving.unit.compatibleUnits(weights: weights) }

    /// Takes the saved food's latest name, serving, macros and weights; keeps
    /// the amount (it is still measured in a unit the food converts to), else
    /// resets it to one serving.
    mutating func refresh(from food: Food) {
        name = food.name
        perServing = food.perServing
        weights = food.weights
        source = food.source
        if food.serving.unit.convert(1, to: amount.unit, weights: food.weights) == nil {
            amount = food.serving
        }
        serving = food.serving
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
