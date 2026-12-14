import Foundation
import UIKit

/// Health Canada's Canadian Nutrient File (2026), bundled with the app as the
/// `CanadianNutrientFile` data asset (built by `tools/cnf/build_cnf_bundle.py`).
/// Add Food searches it offline next to the saved foods; a pick becomes a
/// saved `Food` (per 100 g, with grams per piece / per ml, and its source).
///
/// Fail loud: if the asset can't be read, `state` says so and Add Food shows
/// it; nothing stands in for the list.
@MainActor
final class FoodDatabase: ObservableObject {

    struct Piece: Hashable, Sendable {
        /// "large egg", "breast", "medium (18cm to 20cm long)".
        let name: String
        let grams: Double
    }

    struct Volume: Hashable, Sendable {
        /// "" for the food as is, else "slices", "chopped or diced"…
        let form: String
        let gramsPerMl: Double
    }

    struct Entry: Identifiable, Hashable, Sendable {
        /// CNF Food_Code.
        let code: Int
        /// English name, as Health Canada writes it ("Chicken, broiler, breast, meat, roasted").
        let name: String
        let nameFr: String
        /// CNF food group (1 Dairy and Egg Products … 25 Snacks).
        let group: Int
        let per100g: Macros
        /// Weights per piece, the one offered first first.
        let pieces: [Piece]
        /// Weights per ml by form, the food-as-is form first.
        let volumes: [Volume]
        fileprivate let words: SearchWords

        var id: Int { code }

        static func == (a: Entry, b: Entry) -> Bool { a.code == b.code }
        func hash(into hasher: inout Hasher) { hasher.combine(code) }
    }

    enum State {
        case notLoaded
        case loading
        case loaded([Entry])
        case failed(String)
    }

    static let shared = FoodDatabase()
    nonisolated static let assetName = "CanadianNutrientFile"
    /// For credits beside the results and on Sources.
    static let attribution = "Canadian Nutrient File, Health Canada, 2026. Contains information licensed under the Open Government Licence – Canada."
    static let licenceURL = URL(string: "https://open.canada.ca/en/open-government-licence-canada")!
    static let datasetURL = URL(string: "https://open.canada.ca/data/en/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109")!

    @Published private(set) var state: State = .notLoaded

    var entries: [Entry] {
        if case .loaded(let entries) = state { return entries }
        return []
    }

    /// Reads the bundled list off the main thread, once.
    func loadIfNeeded() {
        switch state {
        case .notLoaded, .failed: break
        case .loading, .loaded: return
        }
        state = .loading
        Task.detached(priority: .userInitiated) {
            let result: State
            do {
                result = .loaded(try FoodDatabase.loadEntries())
            } catch {
                Log.debug("[FoodDatabase] load failed: \(error)")
                result = .failed("Couldn't read Health Canada's food list (\(error.localizedDescription)).")
            }
            await MainActor.run { FoodDatabase.shared.state = result }
        }
    }

    func search(_ query: String, excluding codes: Swift.Set<String> = [], limit: Int = 40) -> [Entry] {
        Self.search(query, in: entries, excluding: codes, limit: limit)
    }

    // MARK: - loading

    enum LoadError: LocalizedError {
        case missingAsset
        case empty

        var errorDescription: String? {
            switch self {
            case .missingAsset: return "the data asset is missing from the app"
            case .empty: return "it holds no foods"
            }
        }
    }

    nonisolated static func loadEntries(bundle: Bundle = .main) throws -> [Entry] {
        guard let asset = NSDataAsset(name: assetName, bundle: bundle) else { throw LoadError.missingAsset }
        return try decodeEntries(asset.data)
    }

    nonisolated static func decodeEntries(_ data: Data) throws -> [Entry] {
        let file = try JSONDecoder().decode(RawFile.self, from: data)
        guard !file.foods.isEmpty else { throw LoadError.empty }
        return file.foods.map { raw in
            Entry(code: raw.c, name: raw.n, nameFr: raw.nf, group: raw.g,
                  per100g: Macros(calories: raw.m[0], protein: raw.m[1], carbs: raw.m[2], fat: raw.m[3]),
                  pieces: (raw.p ?? []).map { Piece(name: $0.en, grams: $0.value) },
                  volumes: (raw.v ?? []).map { Volume(form: $0.en, gramsPerMl: $0.value) },
                  words: SearchWords(name: raw.n, others: [raw.nf, raw.a ?? "", raw.af ?? ""]))
        }
    }

    private struct RawFile: Decodable {
        let edition: String
        let foods: [RawFood]
    }

    private struct RawFood: Decodable {
        let c: Int
        let n: String
        let nf: String
        let g: Int
        let a: String?
        let af: String?
        /// kcal, protein, carbs, fat per 100 g.
        let m: [Double]
        let p: [RawMeasure]?
        let v: [RawMeasure]?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.c = try c.decode(Int.self, forKey: .c)
            n = try c.decode(String.self, forKey: .n)
            nf = try c.decode(String.self, forKey: .nf)
            g = try c.decode(Int.self, forKey: .g)
            a = try c.decodeIfPresent(String.self, forKey: .a)
            af = try c.decodeIfPresent(String.self, forKey: .af)
            m = try c.decode([Double].self, forKey: .m)
            guard m.count == 4 else {
                throw DecodingError.dataCorruptedError(forKey: .m, in: c, debugDescription: "food \(self.c): expected 4 values")
            }
            p = try c.decodeIfPresent([RawMeasure].self, forKey: .p)
            v = try c.decodeIfPresent([RawMeasure].self, forKey: .v)
        }

        private enum CodingKeys: String, CodingKey { case c, n, nf, g, a, af, m, p, v }
    }

    /// `["large egg", "oeufs large (gros)", 52.61]`.
    private struct RawMeasure: Decodable {
        let en: String
        let fr: String
        let value: Double

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            en = try c.decode(String.self)
            fr = try c.decode(String.self)
            value = try c.decode(Double.self)
        }
    }

    // MARK: - search

    /// Folded words of a food's names, worked out once at load.
    fileprivate struct SearchWords: Sendable {
        /// The English name's comma-separated parts, each as words:
        /// "Chicken, broiler, breast" → [["chicken"], ["broiler"], ["breast"]].
        let parts: [[String]]
        /// Words of the French name and of both alternate names.
        let others: [String]

        init(name: String, others: [String]) {
            parts = name.split(separator: ",").map { FoodDatabase.words(String($0)) }.filter { !$0.isEmpty }
            self.others = others.flatMap { FoodDatabase.words($0) }
        }
    }

    /// Lower case, accents and ligatures dropped ("Œuf" → "oeuf").
    nonisolated static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "Æ", with: "ae")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    nonisolated static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    // Ranking. Health Canada names foods from the general to the particular
    // ("Grains, rice, white, long-grain, cooked"), often under a one-word
    // category ("Fish", "Sweets"), and lists basic foods beside prepared ones
    // that share their words ("Chicken breast tenders, breaded"). Tuned by
    // hand on common searches (egg, rice, chicken breast, oatmeal, steak…).

    /// A typed word found in the name's first, second, third or later part.
    private nonisolated static let partWeights: [Double] = [4.0, 3.4, 3.0, 2.6]
    /// Everyday groups: dairy and egg, fats and oils, poultry, breakfast
    /// cereals, fruits, pork, vegetables, nuts and seeds, beef, fish,
    /// legumes, lamb/veal/game, cereals/grains/pasta.
    private nonisolated static let everydayGroups: Swift.Set<Int> = [1, 4, 5, 8, 9, 10, 11, 12, 13, 15, 16, 17, 20]
    /// Baby foods, fast foods, mixed dishes, snacks.
    private nonisolated static let preparedGroups: Swift.Set<Int> = [3, 21, 22, 25]
    private nonisolated static let plainWords: Swift.Set<String> = ["raw", "cooked", "boiled", "roasted", "baked",
                                                                     "broiled", "plain", "whole", "fresh", "dry"]
    private nonisolated static let preparedWords: Swift.Set<String> = ["breaded", "battered", "nuggets", "cookie", "cake",
                                                                        "pie", "pastry", "doughnut", "sauce", "gravy", "dressing"]

    /// Foods whose names hold every word of `query` (as the start of a word, in
    /// any order, English or French; "eggs" also finds "egg"), best first:
    /// whole words over word starts, words early in the name over late ones,
    /// few other words, everyday foods over prepared ones ("chicken breast"
    /// → the roasted breast before breaded tenders); then shorter names.
    nonisolated static func search(_ query: String, in entries: [Entry], excluding codes: Swift.Set<String> = [],
                                   limit: Int = 40) -> [Entry] {
        var tokens: [String] = []
        for word in words(query) where !tokens.contains(word) { tokens.append(word) }
        guard !tokens.isEmpty, tokens.joined().count >= 2 else { return [] }
        let variants = tokens.map { token -> [String] in
            var forms = [token]
            if token.count > 3, token.hasSuffix("es") { forms.append(String(token.dropLast(2))) }
            if token.count > 3, token.hasSuffix("s") { forms.append(String(token.dropLast())) }
            return forms
        }
        let typed = Swift.Set(variants.joined())

        var scored: [(entry: Entry, score: Double)] = []
        for entry in entries where !codes.contains(String(entry.code)) {
            if let score = score(entry, variants: variants, typed: typed) {
                scored.append((entry, score))
            }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.entry.name.count != b.entry.name.count { return a.entry.name.count < b.entry.name.count }
            return a.entry.code < b.entry.code
        }
        return scored.prefix(limit).map { $0.entry }
    }

    /// Nil when a typed word is missing from the food's names.
    private nonisolated static func score(_ entry: Entry, variants: [[String]], typed: Swift.Set<String>) -> Double? {
        let parts = entry.words.parts
        var score = 0.0
        var matched = Swift.Set<Int>()  // part * 1000 + word
        for forms in variants {
            var best: (value: Double, at: Int)?
            for (i, part) in parts.enumerated() {
                for (j, word) in part.enumerated() where forms.contains(where: { word.hasPrefix($0) }) {
                    let value = partWeights[min(i, partWeights.count - 1)] * (forms.contains(word) ? 1 : 0.6)
                    if best == nil || value > best!.value { best = (value, i * 1000 + j) }
                }
            }
            if let best {
                score += best.value
                matched.insert(best.at)
            } else if entry.words.others.contains(where: { word in forms.contains { word.hasPrefix($0) } }) {
                score += 1
            } else {
                return nil
            }
        }
        // Words nobody typed: costly in the first two parts (a one-word first
        // part is usually a category, so it costs little), cheap after.
        for (i, part) in parts.enumerated() {
            for j in part.indices where !matched.contains(i * 1000 + j) {
                if i >= 2 {
                    score -= 0.04
                } else {
                    score -= (i == 0 && part.count == 1) ? 0.15 : 0.45
                }
            }
        }
        if everydayGroups.contains(entry.group) { score += 0.5 }
        if preparedGroups.contains(entry.group) { score -= 0.6 }
        let laterWords = parts.dropFirst().joined()
        score += 0.15 * Double(min(2, laterWords.filter { plainWords.contains($0) }.count))
        // More household measures: a food people measure in many ways.
        score += 0.06 * Double(min(6, entry.pieces.count + entry.volumes.count))
        if parts.joined().contains(where: { preparedWords.contains($0) && !typed.contains($0) }) { score -= 0.8 }
        return score
    }

    // MARK: - picking a food

    /// A food ready to save: per 100 g, measurable by `piece` and `volume`
    /// when given (default: the entry's first of each).
    nonisolated static func food(from entry: Entry, piece: Piece? = nil, volume: Volume? = nil) -> Food {
        let piece = piece ?? entry.pieces.first
        let volume = volume ?? entry.volumes.first
        let weights: GramWeights? = (piece == nil && volume == nil) ? nil
            : GramWeights(perPiece: piece?.grams, pieceName: piece?.name,
                          perMl: volume?.gramsPerMl, volumeForm: volume?.form)
        return Food(name: entry.name, serving: ServingSize(amount: 100, unit: .g), perServing: entry.per100g,
                    weights: weights, source: FoodSource(database: .canadianNutrientFile, code: String(entry.code)))
    }
}
