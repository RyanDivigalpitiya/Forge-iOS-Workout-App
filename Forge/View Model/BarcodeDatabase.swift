import Foundation
import UIKit

/// Open Food Facts' products sold in Canada, bundled with the app as the
/// `OpenFoodFactsCanada` data asset (built by `tools/off/build_off_bundle.py`):
/// a tab-separated list sorted by barcode, read once and searched by binary
/// search. Add Food's Scan Barcode looks a scan up here offline; a product
/// becomes a saved `Food` (the label's serving, its piece or cup weight, its
/// source) when it goes into a meal.
///
/// The list is under the Open Database License: its own header carries the
/// notice, and Settings → Sources offers the file as it is.
///
/// Fail loud: if the asset can't be read or isn't what it should be, `state`
/// says so and Scan Barcode shows it; nothing stands in for the list.
@MainActor
final class BarcodeDatabase: ObservableObject {

    /// One product as Open Food Facts lists it.
    struct Product: Equatable, Sendable {
        /// The barcode zero-padded to 14 digits (`Barcode.key`).
        let code: String
        let name: String
        let brand: String
        /// The values are per 100 g, or per 100 ml (`.ml`).
        let basis: ServingUnit
        /// Calories and macros per 100 of `basis`; nil when any is missing.
        let per100: Macros?
        /// The label's serving in `basis` units, and its household measure ("2 slices").
        let serving: Double?
        let household: String
        /// Grams in one piece (nil name: an unnamed piece), and in one ml.
        let pieceGrams: Double?
        let pieceName: String?
        let gramsPerMl: Double?
        let issues: [Issue]

        /// "Oikos Greek Yogurt": the brand first when the name doesn't say it.
        var displayName: String {
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            guard !brand.isEmpty else { return trimmedName }
            guard !trimmedName.isEmpty else { return brand }
            let brandWord = FoodDatabase.words(brand).first ?? ""
            if !brandWord.isEmpty, FoodDatabase.words(trimmedName).contains(brandWord) { return trimmedName }
            return String((brand + " " + trimmedName).prefix(Validation.maxFoodNameLength))
        }

        /// The label's serving as printed ("2 slices (79 g)", "250 ml"), or the basis.
        var servingText: String {
            guard let serving else { return "100 \(basis.rawValue)" }
            let metric = basis.displayAmount(serving) + " " + basis.rawValue
            return household.isEmpty ? metric : "\(household) (\(metric))"
        }
    }

    /// A problem with a product's numbers, flagged by the builder (from its
    /// own checks and Open Food Facts'), never fixed.
    enum Issue: String, Sendable, CaseIterable {
        case range, energy, serving, carbs, fat

        var message: String {
            switch self {
            case .range: return "A value is impossible (more than 100 g in 100 g)."
            case .energy: return "Its calories don\u{2019}t match its protein, carbs and fat."
            case .serving: return "Its serving size is incomplete, so its values may be off."
            case .carbs: return "Its sugars and starch add up to more than its carbs."
            case .fat: return "Its saturated fat is more than its fat."
            }
        }
    }

    enum State {
        case notLoaded
        case loading
        case loaded(Index)
        case failed(String)
    }

    static let shared = BarcodeDatabase()
    nonisolated static let assetName = "OpenFoodFactsCanada"
    /// Credits beside a product and on Sources (ODbL asks for both the notice and links).
    static let attribution = "Contains information from Open Food Facts, available under the Open Database License (ODbL)."
    static let siteURL = URL(string: "https://world.openfoodfacts.org")!
    static let licenceURL = URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!
    nonisolated static let columns = ["code", "name", "brand", "per", "kcal", "protein", "carbs", "fat",
                                      "serving", "household", "piece_g", "piece", "ml_g", "issues"]

    @Published private(set) var state: State = .notLoaded

    var index: Index? {
        if case .loaded(let index) = state { return index }
        return nil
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
                result = .loaded(try BarcodeDatabase.loadIndex())
            } catch {
                Log.debug("[BarcodeDatabase] load failed: \(error)")
                result = .failed("Couldn\u{2019}t read Open Food Facts\u{2019} product list (\(error.localizedDescription)).")
            }
            await MainActor.run { BarcodeDatabase.shared.state = result }
        }
    }

    // MARK: - the list

    enum LoadError: LocalizedError {
        case missingAsset
        case notUTF8
        case badHeader(String)
        case badLine(Int)
        case unsorted(Int)
        case countMismatch(expected: Int, found: Int)

        var errorDescription: String? {
            switch self {
            case .missingAsset: return "the data asset is missing from the app"
            case .notUTF8: return "it isn\u{2019}t UTF-8 text"
            case .badHeader(let what): return "its header is wrong (\(what))"
            case .badLine(let line): return "line \(line) is malformed"
            case .unsorted(let line): return "it isn\u{2019}t sorted by barcode at line \(line)"
            case .countMismatch(let expected, let found): return "it says \(expected) products but holds \(found)"
            }
        }
    }

    /// The list in memory: its bytes and where each product's line starts.
    struct Index: Sendable {
        let bytes: [UInt8]
        /// Offsets of the product lines, in barcode order.
        let lineStarts: [Int]
        /// "2026-12-12": the Open Food Facts export it was made from.
        let exportDate: String

        var count: Int { lineStarts.count }

        /// The product with this 14-digit key, if listed.
        func product(forKey key: String) -> Product? {
            let target = Array(key.utf8)
            guard target.count == 14 else { return nil }
            var low = 0
            var high = lineStarts.count - 1
            while low <= high {
                let mid = (low + high) / 2
                let start = lineStarts[mid]
                var order = 0
                for i in 0..<14 where bytes[start + i] != target[i] {
                    order = bytes[start + i] < target[i] ? -1 : 1
                    break
                }
                if order == 0 { return BarcodeDatabase.parse(line: line(at: mid)) }
                if order < 0 { low = mid + 1 } else { high = mid - 1 }
            }
            return nil
        }

        /// The first listed of `keys` (`Barcode.keys(for:symbology:)`).
        func product(forKeys keys: [String]) -> Product? {
            for key in keys {
                if let product = product(forKey: key) { return product }
            }
            return nil
        }

        func line(at i: Int) -> Substring {
            let start = lineStarts[i]
            var end = start
            while end < bytes.count, bytes[end] != UInt8(ascii: "\n") { end += 1 }
            return Substring(decoding: bytes[start..<end], as: UTF8.self)
        }
    }

    nonisolated static func loadIndex(bundle: Bundle = .main) throws -> Index {
        guard let asset = NSDataAsset(name: assetName, bundle: bundle) else { throw LoadError.missingAsset }
        return try makeIndex([UInt8](asset.data))
    }

    /// Checks the list as it indexes it: the header, every line's shape, the
    /// order binary search relies on, and the product count it states.
    nonisolated static func makeIndex(_ bytes: [UInt8]) throws -> Index {
        let newline = UInt8(ascii: "\n")
        var exportDate: String?
        var statedCount: Int?
        var sawColumns = false
        var starts: [Int] = []
        starts.reserveCapacity(140_000)
        var lineNumber = 0
        var start = 0
        var previous: ArraySlice<UInt8>?
        while start < bytes.count {
            var end = start
            while end < bytes.count, bytes[end] != newline { end += 1 }
            lineNumber += 1
            let line = bytes[start..<end]
            if !sawColumns {
                guard let text = String(validating: line, as: UTF8.self) else { throw LoadError.notUTF8 }
                if text.hasPrefix("# export: ") {
                    exportDate = String(text.dropFirst("# export: ".count))
                } else if text.hasPrefix("# products: ") {
                    statedCount = Int(text.dropFirst("# products: ".count))
                } else if text.hasPrefix("#") {
                    // The licence notice and notes.
                } else if text == columns.joined(separator: "\t") {
                    sawColumns = true
                } else {
                    throw LoadError.badHeader("unexpected columns")
                }
            } else if !line.isEmpty {
                // 14 digits then a tab, and 14 fields in all.
                guard line.count > 15, line[start + 14] == UInt8(ascii: "\t"),
                      line[start..<start + 14].allSatisfy({ $0 >= 48 && $0 <= 57 }),
                      line.reduce(0, { $1 == 9 ? $0 + 1 : $0 }) == columns.count - 1 else {
                    throw LoadError.badLine(lineNumber)
                }
                let key = line[start..<start + 14]
                if let previous, !previous.lexicographicallyPrecedes(key) { throw LoadError.unsorted(lineNumber) }
                previous = key
                starts.append(start)
            }
            start = end + 1
        }
        guard let exportDate else { throw LoadError.badHeader("no export date") }
        guard let statedCount else { throw LoadError.badHeader("no product count") }
        guard sawColumns else { throw LoadError.badHeader("no columns") }
        guard statedCount == starts.count else {
            throw LoadError.countMismatch(expected: statedCount, found: starts.count)
        }
        guard String(validating: bytes, as: UTF8.self) != nil else { throw LoadError.notUTF8 }
        return Index(bytes: bytes, lineStarts: starts, exportDate: exportDate)
    }

    /// One product line (already checked to have 14 fields).
    nonisolated static func parse(line: Substring) -> Product? {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count == columns.count else { return nil }
        func number(_ i: Int) -> Double? { f[i].isEmpty ? nil : Double(f[i]) }
        let values = [number(4), number(5), number(6), number(7)]
        let per100: Macros? = values.contains(where: { $0 == nil }) ? nil
            : Macros(calories: values[0]!, protein: values[1]!, carbs: values[2]!, fat: values[3]!)
        let pieceGrams = number(10)
        return Product(code: f[0], name: f[1], brand: f[2], basis: f[3] == "ml" ? .ml : .g,
                       per100: per100, serving: number(8), household: f[9],
                       pieceGrams: pieceGrams, pieceName: (pieceGrams == nil || f[11].isEmpty) ? nil : f[11],
                       gramsPerMl: number(12),
                       issues: f[13].split(separator: ";").compactMap { Issue(rawValue: String($0)) })
    }

    // MARK: - a scanned product

    /// A food ready to save: the label's serving (else 100 g or ml) with the
    /// values for it, unrounded; measurable by the piece or cup the label
    /// gives. Nil when the product has no calories and macros.
    nonisolated static func food(from product: Product) -> Food? {
        guard let per100 = product.per100 else { return nil }
        let amount = product.serving ?? 100
        let weights: GramWeights? = (product.pieceGrams == nil && product.gramsPerMl == nil) ? nil
            : GramWeights(perPiece: product.pieceGrams, pieceName: product.pieceName,
                          perMl: product.gramsPerMl, volumeForm: nil)
        return Food(name: product.displayName, serving: ServingSize(amount: amount, unit: product.basis),
                    perServing: per100 * (amount / 100), weights: weights,
                    source: FoodSource(database: .openFoodFacts, code: product.code), barcode: product.code)
    }

    /// The whole list as shipped, to share under the ODbL (Settings → Sources).
    nonisolated static func bundledFile(bundle: Bundle = .main) throws -> Data {
        guard let asset = NSDataAsset(name: assetName, bundle: bundle) else { throw LoadError.missingAsset }
        return asset.data
    }
}
