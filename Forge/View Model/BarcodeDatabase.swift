import Compression
import Foundation

/// Where a scanned barcode is looked up, in order, after the saved foods:
/// Open Food Facts' products sold in Canada, then USDA FoodData Central's US
/// branded foods (both bundled in "Forge/Barcode Lists", built by
/// `tools/barcodes/`, read in place), then Open Food Facts online
/// (`OpenFoodFactsLookup`) only when neither has the product with its values.
/// A product becomes a saved `Food` (the label's serving, its piece or cup
/// weight, its source) when it goes into a meal.
///
/// Fail loud: a list that can't be opened or read, or an online lookup that
/// fails, is said on Scan Barcode (and in Sources); nothing stands in.
enum BarcodeDatabase {

    /// One product as a list (or Open Food Facts online) has it.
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
        let source: FoodSource.Database

        /// "Oikos Greek Yogurt": the brand first when the name doesn't say it.
        /// A product listed with values but no name or brand is "Unnamed
        /// product 2999999999991" (a food needs a name; rename it in Edit Entry).
        var displayName: String {
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            if trimmedName.isEmpty && brand.isEmpty { return "Unnamed product \(Barcode.display(code))" }
            guard !brand.isEmpty else { return trimmedName }
            guard !trimmedName.isEmpty else { return brand }
            let brandWord = FoodDatabase.words(brand).first ?? ""
            if !brandWord.isEmpty, FoodDatabase.words(trimmedName).contains(brandWord) { return trimmedName }
            return String((brand + " " + trimmedName).prefix(Validation.maxFoodNameLength))
        }

        /// Listed with a name or a brand.
        var hasName: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty || !brand.isEmpty }

        /// The label's serving as printed ("2 slices (79 g)", "250 ml"), or the basis.
        var servingText: String {
            guard let serving else { return "100 \(basis.rawValue)" }
            let metric = basis.displayAmount(serving) + " " + basis.rawValue
            return household.isEmpty ? metric : "\(household) (\(metric))"
        }
    }

    /// A problem with a product's numbers, flagged (by the list builders'
    /// checks, Open Food Facts' own, or `LabelRules` online), never fixed.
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

    /// Credits beside a product and on Sources (ODbL asks for both the notice and links).
    static let attribution = "Contains information from Open Food Facts, available under the Open Database License (ODbL)."
    static let siteURL = URL(string: "https://world.openfoodfacts.org")!
    static let licenceURL = URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!
    static let usdaURL = URL(string: "https://fdc.nal.usda.gov")!
    static let columns = ["code", "name", "brand", "per", "kcal", "protein", "carbs", "fat",
                          "serving", "household", "piece_g", "piece", "ml_g", "issues"]

    // MARK: - the bundled lists

    /// A bundled list, opened or not.
    enum Slot: Sendable {
        case open(ProductList)
        case failed(name: String, message: String)
    }

    /// Open Food Facts' Canadian products first (Canadian labels), then USDA's.
    static let slots: [Slot] = [
        openSlot(resource: "off-canada", source: .openFoodFacts, name: "Open Food Facts\u{2019} Canadian products"),
        openSlot(resource: "usda-branded", source: .usdaBrandedFoods, name: "USDA\u{2019}s branded foods"),
    ]

    private static func openSlot(resource: String, source: FoodSource.Database, name: String) -> Slot {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "fbl") else {
            return .failed(name: name, message: "Couldn\u{2019}t read \(name): the list is missing from the app.")
        }
        do {
            return .open(try ProductList(data: Data(contentsOf: url, options: .alwaysMapped), source: source, name: name))
        } catch {
            Log.debug("[BarcodeDatabase] \(resource) failed to open: \(error)")
            return .failed(name: name, message: "Couldn\u{2019}t read \(name) (\(error.localizedDescription)).")
        }
    }

    // MARK: - looking a barcode up

    enum Outcome: Equatable {
        /// A product with its calories and macros.
        case found(Product)
        /// Listed, but not with all four values (anywhere it was found); the
        /// online check's problem when it couldn't be made.
        case noValues(Product, problems: [String])
        /// Nowhere. `problems`: a list that couldn't be read, an online check
        /// that couldn't be made: the product may be in them.
        case notFound(problems: [String])
    }

    /// The bundled lists in order, then Open Food Facts online if none has it
    /// with its values.
    static func lookUp(_ keys: [String], online: (([String]) async -> OpenFoodFactsLookup.Result)? = nil) async -> Outcome {
        var withoutValues: Product?
        var problems: [String] = []
        for slot in slots {
            switch slot {
            case .failed(_, let message):
                problems.append(message)
            case .open(let list):
                do {
                    if let product = try list.product(forKeys: keys) {
                        if product.per100 != nil { return .found(product) }
                        withoutValues = withoutValues ?? product
                    }
                } catch {
                    problems.append("Couldn\u{2019}t read \(list.name) (\(error.localizedDescription)).")
                }
            }
        }
        let lookup = online ?? { await OpenFoodFactsLookup.product(forKeys: $0) }
        switch await lookup(keys) {
        case .found(let product):
            if product.per100 != nil { return .found(product) }
            withoutValues = withoutValues ?? product
        case .notFound:
            break
        case .failed(let message):
            problems.append(message)
        }
        if let withoutValues { return .noValues(withoutValues, problems: problems) }
        return .notFound(problems: problems)
    }

    /// The bundled list's own entry for a saved food's source (its listed
    /// problems and label serving), if it came from one and is still there.
    static func listedProduct(_ source: FoodSource?) -> Product? {
        guard let source else { return nil }
        for slot in slots {
            if case .open(let list) = slot, list.source == source.database {
                return try? list.product(forKey: source.code)
            }
        }
        return nil
    }

    // MARK: - a scanned product

    /// A food ready to save: the label's serving (else 100 g or ml) with the
    /// values for it, unrounded; measurable by the piece or cup the label
    /// gives. Nil when the product has no calories and macros.
    static func food(from product: Product) -> Food? {
        guard let per100 = product.per100 else { return nil }
        let amount = product.serving ?? 100
        let weights: GramWeights? = (product.pieceGrams == nil && product.gramsPerMl == nil) ? nil
            : GramWeights(perPiece: product.pieceGrams, pieceName: product.pieceName,
                          perMl: product.gramsPerMl, volumeForm: nil)
        return Food(name: product.displayName, serving: ServingSize(amount: amount, unit: product.basis),
                    perServing: per100 * (amount / 100), weights: weights,
                    source: FoodSource(database: product.source, code: product.code), barcode: product.code)
    }

    /// Open Food Facts' bundled list as tab-separated text, licence notice
    /// first: the ODbL's offer of the database made from theirs (Sources).
    static func openFoodFactsText() throws -> Data {
        switch slots[0] {
        case .open(let list): return try list.text()
        case .failed(_, let message): throw ProductList.ListError.unreadable(message)
        }
    }
}

/// A bundled barcode list (`tools/barcodes/labels.py`, `write_list`): a
/// header, then product lines sorted by barcode in raw-DEFLATE blocks of
/// about 32 KB with an index of each block's first barcode. The file is
/// memory-mapped; a lookup unpacks one block. Opening checks the header and
/// the index; `BarcodeTests` reads every line.
struct ProductList: Sendable {

    enum ListError: LocalizedError {
        case notAList
        case badHeader(String)
        case badIndex(Int)
        case badBlock(Int)
        case badLine(String)
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .notAList: return "it isn\u{2019}t a Forge barcode list"
            case .badHeader(let what): return "its header is wrong (\(what))"
            case .badIndex(let i): return "its index is wrong at block \(i)"
            case .badBlock(let i): return "block \(i) is damaged"
            case .badLine(let code): return "the line for \(code) is malformed"
            case .unreadable(let message): return message
            }
        }
    }

    struct Block: Sendable {
        /// The block's first barcode, 14 ASCII digits.
        let firstKey: [UInt8]
        let offset: Int
        let packedLength: Int
        let rawLength: Int
    }

    let source: FoodSource.Database
    /// "Open Food Facts' Canadian products", for messages.
    let name: String
    let data: Data
    /// The '#' header lines and the column line.
    let header: String
    /// "2026-12-12": the export or release it was made from.
    let exportDate: String
    /// Products, as the header states.
    let count: Int
    let blocks: [Block]
    let blocksStart: Int

    static let magic = Array("FORGEBL1".utf8)
    private static let entrySize = 26

    init(data: Data, source: FoodSource.Database, name: String) throws {
        self.data = data
        self.source = source
        self.name = name
        guard data.count >= 16, Array(data.prefix(8)) == Self.magic else { throw ListError.notAList }
        let headerLength = Int(Self.uint32(data, at: 8))
        guard 12 + headerLength + 4 <= data.count,
              let header = String(data: data.subdata(in: 12..<12 + headerLength), encoding: .utf8) else {
            throw ListError.badHeader("unreadable")
        }
        let lines = header.split(separator: "\n").map(String.init)
        guard lines.last == BarcodeDatabase.columns.joined(separator: "\t") else { throw ListError.badHeader("columns") }
        guard let date = lines.first(where: { $0.hasPrefix("# export: ") })?.dropFirst("# export: ".count) else {
            throw ListError.badHeader("no export date")
        }
        guard let stated = lines.first(where: { $0.hasPrefix("# products: ") })
            .flatMap({ Int($0.dropFirst("# products: ".count)) }) else { throw ListError.badHeader("no product count") }
        self.header = header
        exportDate = String(date)
        count = stated

        let blockCount = Int(Self.uint32(data, at: 12 + headerLength))
        let indexStart = 16 + headerLength
        blocksStart = indexStart + blockCount * Self.entrySize
        guard blockCount > 0, blocksStart <= data.count else { throw ListError.badIndex(0) }
        var blocks: [Block] = []
        blocks.reserveCapacity(blockCount)
        for i in 0..<blockCount {
            let at = indexStart + i * Self.entrySize
            let key = Array(data[(data.startIndex + at)..<(data.startIndex + at + 14)])
            let block = Block(firstKey: key, offset: Int(Self.uint32(data, at: at + 14)),
                              packedLength: Int(Self.uint32(data, at: at + 18)),
                              rawLength: Int(Self.uint32(data, at: at + 22)))
            guard key.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  blocksStart + block.offset + block.packedLength <= data.count,
                  blocks.last.map({ $0.firstKey.lexicographicallyPrecedes(key) }) ?? true else {
                throw ListError.badIndex(i)
            }
            blocks.append(block)
        }
        self.blocks = blocks
    }

    private static func uint32(_ data: Data, at offset: Int) -> UInt32 {
        var value: UInt32 = 0
        for i in 0..<4 { value |= UInt32(data[data.startIndex + offset + i]) << (8 * UInt32(i)) }
        return value
    }

    /// Block `i`'s product lines, unpacked.
    func lines(inBlock i: Int) throws -> [UInt8] {
        let block = blocks[i]
        var out = [UInt8](repeating: 0, count: block.rawLength)
        let start = data.startIndex + blocksStart + block.offset
        let written = data[start..<(start + block.packedLength)].withUnsafeBytes { packed -> Int in
            out.withUnsafeMutableBufferPointer { raw in
                guard let src = packed.bindMemory(to: UInt8.self).baseAddress, let dst = raw.baseAddress else { return 0 }
                return compression_decode_buffer(dst, block.rawLength, src, block.packedLength, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == block.rawLength, out.last == UInt8(ascii: "\n") else { throw ListError.badBlock(i) }
        return out
    }

    /// The product with this 14-digit key, if listed.
    func product(forKey key: String) throws -> BarcodeDatabase.Product? {
        let target = Array(key.utf8)
        guard target.count == 14 else { return nil }
        // The last block starting at or before the key.
        var low = 0
        var high = blocks.count - 1
        var found = -1
        while low <= high {
            let mid = (low + high) / 2
            if blocks[mid].firstKey.lexicographicallyPrecedes(target) || blocks[mid].firstKey == target {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard found >= 0 else { return nil }
        let bytes = try lines(inBlock: found)
        var start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count, bytes[end] != UInt8(ascii: "\n") { end += 1 }
            guard end - start > 15 else { throw ListError.badBlock(found) }
            let lineKey = bytes[start..<start + 14]
            if lineKey.elementsEqual(target) {
                let line = String(decoding: bytes[start..<end], as: UTF8.self)
                guard let product = Self.parse(line: Substring(line), source: source) else { throw ListError.badLine(key) }
                return product
            }
            if target.lexicographicallyPrecedes(lineKey) { return nil }
            start = end + 1
        }
        return nil
    }

    /// The first listed of `keys` (`Barcode.keys(for:symbology:)`).
    func product(forKeys keys: [String]) throws -> BarcodeDatabase.Product? {
        for key in keys {
            if let product = try product(forKey: key) { return product }
        }
        return nil
    }

    /// The whole list as tab-separated text: the header, then every line.
    func text() throws -> Data {
        var out = Data(header.utf8)
        out.append(UInt8(ascii: "\n"))
        for i in blocks.indices { out.append(contentsOf: try lines(inBlock: i)) }
        return out
    }

    /// One product line (14 tab-separated fields), or nil when malformed.
    static func parse(line: Substring, source: FoodSource.Database) -> BarcodeDatabase.Product? {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count == BarcodeDatabase.columns.count, f[0].count == 14 else { return nil }
        func number(_ i: Int) -> Double? { f[i].isEmpty ? nil : Double(f[i]) }
        let values = [number(4), number(5), number(6), number(7)]
        let per100: Macros? = values.contains(where: { $0 == nil }) ? nil
            : Macros(calories: values[0]!, protein: values[1]!, carbs: values[2]!, fat: values[3]!)
        let pieceGrams = number(10)
        return BarcodeDatabase.Product(
            code: f[0], name: f[1], brand: f[2], basis: f[3] == "ml" ? .ml : .g,
            per100: per100, serving: number(8), household: f[9],
            pieceGrams: pieceGrams, pieceName: (pieceGrams == nil || f[11].isEmpty) ? nil : f[11],
            gramsPerMl: number(12),
            issues: f[13].split(separator: ";").compactMap { BarcodeDatabase.Issue(rawValue: String($0)) },
            source: source)
    }
}
