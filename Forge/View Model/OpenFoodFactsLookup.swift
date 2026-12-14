import Foundation

/// Open Food Facts online: the last place a scanned barcode is looked up,
/// only when neither bundled list has the product with its values. Covers
/// their whole worldwide list and anything added since the bundled export.
/// Sends only the barcode (and the app's name and version); keyless.
///
/// Fail loud: no connection, a busy or failing server, an unreadable answer
/// each come back as `.failed` with a message Scan Barcode shows.
enum OpenFoodFactsLookup {

    enum Result: Equatable {
        case found(BarcodeDatabase.Product)
        case notFound
        case failed(String)
    }

    static let fields = ["code", "product_name", "product_name_en", "product_name_fr", "brands", "nutriments",
                         "serving_size", "serving_quantity", "serving_quantity_unit", "quantity",
                         "product_quantity_unit", "nutrition_data_per", "data_quality_errors_tags"].joined(separator: ",")

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
        // Open Food Facts asks apps to name themselves; no contact address is sent.
        config.httpAdditionalHeaders = ["User-Agent": "Forge/\(version) (iPhone)"]
        return URLSession(configuration: config)
    }()

    /// The barcode as Open Food Facts files it: 8 digits for an EAN-8, else
    /// 13 (a UPC-A with its leading 0), else 14.
    static func code(forKey key: String) -> String {
        let shown = Barcode.display(key)
        if shown.count == 8 { return shown }
        return key.hasPrefix("0") ? String(key.dropFirst()) : key
    }

    /// The first of `keys` Open Food Facts has; stops at the first failure.
    static func product(forKeys keys: [String]) async -> Result {
        for key in keys {
            let result = await product(forKey: key)
            if case .notFound = result { continue }
            return result
        }
        return .notFound
    }

    static func product(forKey key: String) async -> Result {
        // v3, not v2: v2 hung for over 40 s on a barcode it doesn't have
        // (2026-12-13), v3 says 404 at once. Not v3.6: its nutriments are empty.
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v3/product/\(code(forKey: key))?fields=\(fields)") else {
            return .failed("Open Food Facts couldn\u{2019}t be asked (bad barcode).")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch let error as URLError {
            Log.debug("[OpenFoodFactsLookup] \(error)")
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return .failed("No internet connection, so Open Food Facts couldn\u{2019}t be checked online.")
            case .timedOut:
                return .failed("Open Food Facts took too long to answer.")
            case .cancelled:
                return .failed("The online check was stopped.")
            default:
                return .failed("Open Food Facts couldn\u{2019}t be reached (\(error.localizedDescription)).")
            }
        } catch {
            return .failed("Open Food Facts couldn\u{2019}t be reached (\(error.localizedDescription)).")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200, 404:
            break
        case 429:
            return .failed("Open Food Facts is busy (too many lookups): try again in a minute.")
        default:
            return .failed("Open Food Facts answered with an error (\(status)).")
        }
        do {
            guard let product = try parse(data, key: key) else { return .notFound }
            return .found(product)
        } catch {
            Log.debug("[OpenFoodFactsLookup] unreadable answer for \(key): \(error)")
            return .failed("Open Food Facts\u{2019} answer couldn\u{2019}t be read.")
        }
    }

    enum ParseError: Error { case notJSON }

    /// A product from Open Food Facts' API answer (v3, or v2: flat
    /// `nutriments`), by the same rules as the bundled list (`LabelRules`);
    /// nil when it isn't there or has neither a name nor values.
    static func parse(_ data: Data, key: String) throws -> BarcodeDatabase.Product? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.notJSON }
        // v3: "status": "success" / "failure"; v2: 1 / 0.
        if json["status"] as? String == "failure" || number(json["status"]) == 0 { return nil }
        guard let p = json["product"] as? [String: Any] else { return nil }
        func text(_ field: String) -> String { (p[field] as? String) ?? "" }
        let nutriments = p["nutriments"] as? [String: Any] ?? [:]
        func value(_ field: String) -> Double? { number(nutriments[field]) }

        let name = LabelRules.clean([text("product_name_en"), text("product_name"), text("product_name_fr")]
            .first { !LabelRules.clean($0, limit: 1).isEmpty } ?? "", limit: Validation.maxFoodNameLength)
        let brand = LabelRules.clean(text("brands").split(separator: ",").first.map(String.init) ?? "", limit: 60)
        var kcal = value("energy-kcal_100g")
        if kcal == nil, let kj = value("energy-kj_100g") ?? value("energy_100g") { kcal = kj / 4.184 }
        let protein = value("proteins_100g")
        let carbs = value("carbohydrates-total_100g") ?? value("carbohydrates_100g")
        let fat = value("fat_100g")
        let complete = kcal != nil && protein != nil && carbs != nil && fat != nil
        guard !name.isEmpty || complete else { return nil }

        let quantity = number(p["serving_quantity"])
        var serving = LabelRules.parseServing(text("serving_size"), servingQuantity: quantity)
        if serving == nil, let quantity, (0.5...LabelRules.maxServing).contains(quantity) {
            switch text("serving_quantity_unit").lowercased() {
            case "g": serving = LabelRules.Serving(amount: quantity, unit: .g, household: "")
            case "ml": serving = LabelRules.Serving(amount: quantity, unit: .ml, household: "")
            default: break
            }
        }
        let basis: ServingUnit = serving?.unit
            ?? (text("nutrition_data_per").lowercased().contains("ml") || text("product_quantity_unit").lowercased() == "ml"
                ? .ml : LabelRules.basis(fromQuantity: text("quantity")))
        let weights = serving.map {
            LabelRules.householdWeights($0.household, amount: $0.amount, unit: $0.unit, cupMl: LabelRules.canadianCupMl)
        }
        let tags = (p["data_quality_errors_tags"] as? [String]) ?? []
        return BarcodeDatabase.Product(
            code: key, name: name, brand: brand, basis: basis,
            per100: complete ? Macros(calories: kcal!, protein: protein!, carbs: carbs!, fat: fat!) : nil,
            serving: serving?.amount, household: LabelRules.clean(serving?.household ?? "", limit: 40),
            pieceGrams: weights?.pieceGrams, pieceName: weights?.pieceName, gramsPerMl: weights?.gramsPerMl,
            issues: LabelRules.issues(kcal: kcal, protein: protein, carbs: carbs, fat: fat, tags: tags),
            source: .openFoodFacts)
    }

    /// A JSON number or a number in a string (Open Food Facts sends both).
    static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: return n.doubleValue.isFinite ? n.doubleValue : nil
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil }
        default: return nil
        }
    }
}

/// The label rules of `tools/barcodes/labels.py`, for products found online.
/// Keep the two in step: `OpenFoodFactsLookupTests` checks this port against
/// the script's own self-test cases.
enum LabelRules {
    static let canadianCupMl = 250.0
    static let usCupMl = 240.0
    static let maxServing = 2000.0

    struct Serving: Equatable {
        let amount: Double
        let unit: ServingUnit
        let household: String
    }

    struct Weights: Equatable {
        var pieceGrams: Double?
        /// nil with `pieceGrams`: an unnamed piece.
        var pieceName: String?
        var gramsPerMl: Double?
    }

    private static let numberPattern = #"(\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?|[½¼¾⅓⅔⅛])"#
    private static let metric = regex(numberPattern + #"\s*(g|gr|grams?|grammes?|ml|cl|l)\b"#)
    private static let bracketed = regex(#"\(\s*"# + numberPattern + #"\s*(g|gr|grams?|grammes?|ml|cl|l)\s*\)"#)
    private static let leadingCount = regex(#"^(?:per|pour|par)?\s*"# + numberPattern + #"?\s*(.*)$"#)
    private static let fractions: [String: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125]
    /// (pattern, ml); nil ml: the label's cup.
    private static let volumeWords: [(NSRegularExpression, Double?)] = [
        (regex(#"^(?:cups?|tasses?)$"#), nil),
        (regex(#"^(?:tbsp\.?|tablespoons?|c\. ?à ?soupe|c\. ?à ?s\.?|cuill[eè]res? à soupe|cs)$"#), 15),
        (regex(#"^(?:tsp\.?|teaspoons?|c\. ?à ?thé|c\. ?à ?café|c\. ?à ?c\.?|cuill[eè]res? à (?:thé|café)|cc)$"#), 5),
        (regex(#"^(?:fl\.? ?oz|oza)$"#), 29.5735),
        (regex(#"^(?:ml)$"#), 1),
        (regex(#"^(?:cl)$"#), 10),
        (regex(#"^(?:l)$"#), 1000),
    ]
    private static let massWords: Swift.Set<String> = ["g", "gr", "grm", "gm", "gram", "grams", "gramme", "grammes", "kg",
                                                       "oz", "onz", "ounce", "ounces", "lb", "lbs", "mg"]
    private static let volumeQualifiers: Swift.Set<String> = ["dry", "packed", "uncooked", "unprepared", "mix", "powder",
                                                              "drained"]
    private static let notPieces: Swift.Set<String> = ["portion", "portions", "serving", "servings", "part", "parts",
                                                       "partie", "parties", "-", "m", "o", "x", "dry", "prepared",
                                                       "préparé", "amount per serving", "none"]
    private static let genericPieces: Swift.Set<String> = ["ea", "ea.", "each", "pc", "pc.", "pcs", "pce", "pces", "unit",
                                                           "units", "unité", "unités", "piece", "pieces", "pièce",
                                                           "pièces", "morceau", "morceaux", "item", "items"]
    private static let irregular: [String: String] = [
        "candies": "candy", "patties": "patty", "berries": "berry", "cherries": "cherry",
        "strawberries": "strawberry", "pastries": "pastry", "morceaux": "morceau", "gâteaux": "gâteau",
        "knives": "knife", "loaves": "loaf", "leaves": "leaf", "halves": "half", "potatoes": "potato",
        "tomatoes": "tomato", "boxes": "box", "pouches": "pouch", "sandwiches": "sandwich", "peaches": "peach",
        "dishes": "dish"]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are constants; a typo is a programming error caught by the tests.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func groups(_ re: NSRegularExpression, in text: String, anchored: Bool = false)
        -> (range: Range<String.Index>, groups: [String?])? {
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: anchored ? [.anchored] : [],
                                    range: NSRange(location: 0, length: ns.length)),
              let whole = Range(m.range, in: text) else { return nil }
        let found: [String?] = (1..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) }
        }
        return (whole, found)
    }

    /// Whitespace collapsed, the replacement character dropped, cut to `limit`.
    static func clean(_ text: String, limit: Int) -> String {
        let collapsed = text.replacingOccurrences(of: "\u{FFFD}", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let fraction = fractions[text] { return fraction }
        let parts = text.split(separator: " ", maxSplits: 1)
        if parts.count == 2 {
            guard let whole = Double(parts[0]), let rest = number(String(parts[1])) else { return nil }
            return whole + rest
        }
        if text.contains("/") {
            let halves = text.split(separator: "/")
            guard halves.count == 2, let top = Double(halves[0]), let bottom = Double(halves[1]), bottom != 0 else { return nil }
            return top / bottom
        }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    private static func metricAmount(_ value: Double, _ unit: String) -> (Double, ServingUnit)? {
        switch unit.lowercased() {
        case "g", "gr", "gram", "grams", "gramme", "grammes": return (value, .g)
        case "ml": return (value, .ml)
        case "cl": return (value * 10, .ml)
        case "l": return (value * 1000, .ml)
        default: return nil
        }
    }

    /// The label's serving: "2 slices (79 g)" → 79 g, household "2 slices";
    /// "1 cup (250 mL)" → 250 ml; a plain "30 g". Nil when there is none, or
    /// Open Food Facts' own parsed quantity disagrees (the text is ambiguous).
    static func parseServing(_ servingSize: String, servingQuantity: Double?) -> Serving? {
        let text = servingSize.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        var household = ""
        let match: (range: Range<String.Index>, groups: [String?])
        if let m = groups(bracketed, in: text) {
            household = String(text[..<m.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            match = m
        } else if let m = groups(metric, in: text, anchored: true),
                  text[m.range.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty {
            match = m
        } else {
            return nil
        }
        guard let digits = match.groups[0], let value = number(digits), let unitText = match.groups[1],
              let (amount, unit) = metricAmount(value, unitText), (0.5...maxServing).contains(amount) else { return nil }
        if let servingQuantity, abs(servingQuantity - amount) > max(0.51, amount * 0.01) { return nil }
        return Serving(amount: amount, unit: unit, household: household)
    }

    private static func singular(_ noun: String, count: Double) -> String {
        if abs(count - 1) < 1e-9 { return noun }
        var words = noun.components(separatedBy: " ")
        let last = words.removeLast()
        let lower = last.lowercased()
        if let one = irregular[lower] {
            words.append(one)
        } else if lower.count > 3, lower.hasSuffix("s"), !lower.hasSuffix("ss") {
            words.append(String(last.dropLast()))
        } else {
            words.append(last)
        }
        return words.joined(separator: " ")
    }

    /// Grams per piece or per ml from the household measure of a serving in
    /// grams ("2 slices" of 79 g → 39.5 g a slice; "1 cup" of 57 g → 0.228 g
    /// per ml with a 250 ml cup). A serving in ml gives nothing (no density).
    static func householdWeights(_ household: String, amount: Double, unit: ServingUnit, cupMl: Double) -> Weights {
        let none = Weights()
        // USDA: "13 pieces | about".
        let trimmed = (household.split(separator: "|", omittingEmptySubsequences: false).first.map(String.init) ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard unit == .g, !trimmed.isEmpty else { return none }
        let m = groups(leadingCount, in: trimmed)
        var count = 1.0
        if let digits = m?.groups[0] ?? nil {
            guard let parsed = number(digits) else { return none }
            count = parsed
        }
        var noun = ((m?.groups[1]).flatMap { $0 } ?? trimmed).trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,:;")).trimmingCharacters(in: .whitespaces)
        guard count > 0, !noun.isEmpty else { return none }
        noun = noun.replacingOccurrences(of: #"^(?:of|de|d')\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        noun = noun.replacingOccurrences(of: #"\s+(?:of|de|d')$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .lowercased()
        let words = noun.components(separatedBy: " ")
        let measured = (words.count > 1 && words.dropFirst().allSatisfy(volumeQualifiers.contains)) ? words[0] : noun
        let range = NSRange(location: 0, length: (measured as NSString).length)
        for (pattern, ml) in volumeWords where pattern.firstMatch(in: measured, range: range) != nil {
            let perMl = amount / (count * (ml ?? cupMl))
            return (0.03...2.0).contains(perMl) ? Weights(gramsPerMl: perMl) : none
        }
        // As the script: these checks read the noun without its qualifiers.
        if massWords.contains(measured) || notPieces.contains(measured) || measured.split(separator: " ").contains("cm")
            || measured.contains(where: \.isWholeNumber) || noun.count > 30 {
            return none
        }
        if genericPieces.contains(measured) { return Weights(pieceGrams: amount / count) }
        return Weights(pieceGrams: amount / count, pieceName: singular(noun, count: count))
    }

    /// ml when the package is sold by volume ("355 mL", "2 L"), else g.
    static func basis(fromQuantity quantity: String) -> ServingUnit {
        quantity.range(of: #"\d\s*(ml|cl|l|fl\.? ?oz)\b"#, options: [.regularExpression, .caseInsensitive]) != nil ? .ml : .g
    }

    /// An Open Food Facts data-quality tag as an issue, or nil when it isn't
    /// about calories, protein, carbs, fat or the serving.
    static func issue(forTag tag: String) -> BarcodeDatabase.Issue? {
        var tag = tag.trimmingCharacters(in: .whitespaces)
        if tag.hasPrefix("en:") { tag.removeFirst(3) }
        guard !tag.isEmpty, !tag.contains("-prepared-") else { return nil }
        if tag.contains("energy-value") { return .energy }
        if let r = tag.range(of: #"value-(?:total-)?over-\d+(?:-(.+))?$"#, options: .regularExpression) {
            let tail = tag[r]
            let nutrient = tail.range(of: #"over-\d+-"#, options: .regularExpression).map { String(tail[$0.upperBound...]) }
            let macros: Swift.Set<String> = ["fat", "proteins", "carbohydrates", "carbohydrates-total", "energy", "energy-kcal"]
            return (nutrient == nil || macros.contains(nutrient!)) ? .range : nil
        }
        if tag.contains("negative"), ["fat", "protein", "carbohydrate", "energy"].contains(where: tag.contains) { return .range }
        if tag.contains("serving-size") || tag.contains("serving-quantity") { return .serving }
        if tag.hasSuffix("greater-than-carbohydrates") || tag.hasSuffix("greater-than-carbohydrates-total") { return .carbs }
        if tag.hasSuffix("greater-than-fat") { return .fat }
        return nil
    }

    /// The checks on values as typed for a serving (Scanned Food): per 100 g
    /// or ml when the serving is in g or ml, else per serving without the
    /// impossible-value check (it needs grams).
    static func issues(_ macros: Macros, in serving: ServingSize) -> [BarcodeDatabase.Issue] {
        let weighed = (serving.unit == .g || serving.unit == .ml) && serving.amount > 0
        let scale = weighed ? 100 / serving.amount : 1
        let found = issues(kcal: macros.calories * scale, protein: macros.protein * scale,
                           carbs: macros.carbs * scale, fat: macros.fat * scale, tags: [])
        return weighed ? found : found.filter { $0 != .range }
    }

    /// Impossible values, calories off 4/4/9 by more than 20% or 20 kcal, and
    /// Open Food Facts' own checks: flagged, in a fixed order.
    static func issues(kcal: Double?, protein: Double?, carbs: Double?, fat: Double?, tags: [String])
        -> [BarcodeDatabase.Issue] {
        var found = Swift.Set<BarcodeDatabase.Issue>()
        if let kcal, let protein, let carbs, let fat {
            if min(kcal, protein, carbs, fat) < 0 || max(protein, carbs, fat) > 100
                || protein + carbs + fat > 105 || kcal > 950 {
                found.insert(.range)
            }
            if abs(kcal - (4 * protein + 4 * carbs + 9 * fat)) > max(20, 0.2 * kcal) { found.insert(.energy) }
        }
        for tag in tags {
            if let issue = issue(forTag: tag) { found.insert(issue) }
        }
        return BarcodeDatabase.Issue.allCases.filter(found.contains)
    }
}
