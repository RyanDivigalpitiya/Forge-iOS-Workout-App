import Compression
import Foundation
import Testing
@testable import Forge

/// Barcode scanning: reading a barcode the way packages print it (UPC-A,
/// EAN-13, UPC-E, EAN-8), the two bundled lists (Open Food Facts' Canadian
/// products, USDA's branded foods) read in full, the lookup order through
/// them to Open Food Facts online, how a product becomes a food, and finding
/// a scanned food again in the library.
struct BarcodeTests {

    static func list(_ source: FoodSource.Database) -> ProductList? {
        for slot in BarcodeDatabase.slots {
            if case .open(let list) = slot, list.source == source { return list }
        }
        return nil
    }

    private func product(_ code: String, in source: FoodSource.Database = .openFoodFacts) throws -> BarcodeDatabase.Product {
        let list = try #require(Self.list(source))
        return try #require(try list.product(forKeys: Barcode.keys(for: code, symbology: .ean13)))
    }

    // MARK: - barcodes

    @Test func checkDigits() {
        #expect(Barcode.hasValidCheckDigit("0270087808145"))   // EAN-13
        #expect(Barcode.hasValidCheckDigit("270087808145"))    // the same as UPC-A
        #expect(Barcode.hasValidCheckDigit("10012154"))        // EAN-8
        #expect(!Barcode.hasValidCheckDigit("10001252"))       // listed by Open Food Facts, but not a valid EAN-8
        #expect(!Barcode.hasValidCheckDigit("0270087808146"))
        #expect(!Barcode.hasValidCheckDigit("1234"))
    }

    @Test func upcEExpandsToItsUPCA() {
        #expect(Barcode.expandUPCE("04252614") == "042100005264")   // last digit 0–2
        #expect(Barcode.expandUPCE("0425261") == "042100005264")    // no check digit
        #expect(Barcode.expandUPCE("425261") == "042100005264")     // no number system either
        #expect(Barcode.expandUPCE("01234531") == "012300000451")   // last digit 3
        #expect(Barcode.expandUPCE("04252615") == nil)              // wrong check digit
        #expect(Barcode.expandUPCE("24252614") == nil)              // number system must be 0 or 1
    }

    @Test func everyFormOfABarcodeIsTheSameKey() {
        let key = "00270087808145"
        #expect(Barcode.keys(for: "0270087808145", symbology: .ean13) == [key])
        #expect(Barcode.keys(for: "270087808145", symbology: .ean13) == [key])
        #expect(Barcode.keys(for: "0 27008 78081 4 5", symbology: .unknown) == [key])
        #expect(Barcode.keys(for: "04252614", symbology: .upce) == ["00042100005264", "00000004252614"])
        // Typed 8 digits: EAN-8 when its check digit holds, then UPC-E.
        #expect(Barcode.keys(for: "10012154", symbology: .unknown).first == "00000010012154")
        #expect(Barcode.keys(for: "04252614", symbology: .unknown).contains("00042100005264"))
        #expect(Barcode.keys(for: "0000000000000", symbology: .ean13).isEmpty)
    }

    @Test func typedBarcodesAreChecked() {
        #expect(Barcode.problem(withTyped: "0270087808145") == nil)
        #expect(Barcode.problem(withTyped: "270087808145") == nil)
        #expect(Barcode.problem(withTyped: "10012154") == nil)
        #expect(Barcode.problem(withTyped: "") != nil)
        #expect(Barcode.problem(withTyped: "12345") != nil)
        #expect(Barcode.problem(withTyped: "0270087808146") != nil)   // check digit
    }

    @Test func barcodesShowAsPrinted() {
        #expect(Barcode.display("00270087808145") == "270087808145")  // UPC-A
        #expect(Barcode.display("05901234123457") == "5901234123457") // EAN-13
        #expect(Barcode.display("00000010012154") == "10012154")      // EAN-8
    }

    // MARK: - the bundled lists

    @Test func bothListsOpen() throws {
        let off = try #require(Self.list(.openFoodFacts))
        #expect(off.count == 128_744)
        #expect(off.exportDate == "2026-12-12")
        let usda = try #require(Self.list(.usdaBrandedFoods))
        #expect(usda.count == 442_141)
        #expect(usda.exportDate == "2026-10-29")
        // Open Food Facts' Canadian list is asked first.
        if case .open(let first) = BarcodeDatabase.slots.first { #expect(first.source == .openFoodFacts) }
    }

    /// Every line of both lists: the right shape, in barcode order, as many as
    /// the header says, each block starting with its index's barcode; and a
    /// sample of lines found again by lookup.
    @Test(arguments: [FoodSource.Database.openFoodFacts, .usdaBrandedFoods])
    func everyLineReadsBack(_ source: FoodSource.Database) throws {
        let list = try #require(Self.list(source))
        var count = 0
        var previous: ArraySlice<UInt8>?
        for i in list.blocks.indices {
            let bytes = try list.lines(inBlock: i)
            var start = 0
            var first = true
            while start < bytes.count {
                var end = start
                while bytes[end] != UInt8(ascii: "\n") { end += 1 }
                let key = bytes[start..<start + 14]
                #expect(key.allSatisfy { $0 >= 48 && $0 <= 57 })
                #expect(bytes[start..<end].reduce(0) { $1 == 9 ? $0 + 1 : $0 } == 13)
                if first { #expect(Array(key) == list.blocks[i].firstKey); first = false }
                if let previous { #expect(previous.lexicographicallyPrecedes(key)) }
                previous = key
                if count % 997 == 0 {
                    let code = String(decoding: key, as: UTF8.self)
                    #expect(try list.product(forKey: code)?.code == code)
                }
                count += 1
                start = end + 1
            }
        }
        #expect(count == list.count)
        // Open Food Facts' list shares as text with its licence notice first.
        if source == .openFoodFacts {
            let text = try list.text()
            #expect(String(decoding: text.prefix(300), as: UTF8.self).contains("Open Database License"))
        }
    }

    @Test func productsCarryTheLabelsServingAndWeights() throws {
        let turkey = try product("0270087808145")
        #expect(turkey.name == "Roasted Turkey")
        #expect(turkey.brand == "Sobeys")
        #expect(turkey.basis == .g)
        #expect(turkey.per100 == Macros(calories: 120, protein: 20, carbs: 4, fat: 2))
        #expect(turkey.serving == 50)
        #expect(turkey.servingText == "4 slices (50 g)")
        #expect(turkey.pieceGrams == 12.5 && turkey.pieceName == "slice")
        #expect(turkey.displayName == "Sobeys Roasted Turkey")
        #expect(turkey.issues.isEmpty)
        #expect(turkey.source == .openFoodFacts)

        let drink = try product("0810953001067")
        #expect(drink.basis == .ml)
        #expect(drink.servingText == "1 can (473 ml)")
        #expect(try product("0805509083321").gramsPerMl == 0.4)
        #expect(try product("0000000004139").issues == [.energy])
    }

    @Test func usdaProductsUseUSLabelCups() throws {
        // "4 PIECES (32 g)": an unnamed piece of 8 g.
        let dove = try product("0040000532156", in: .usdaBrandedFoods)
        #expect(dove.brand == "Dove")
        #expect(dove.pieceGrams == 8 && dove.pieceName == nil)
        #expect(dove.source == .usdaBrandedFoods)
        // "0.25 cup (40 g)" with a 240 ml US label cup.
        let plums = try product("0073296674798", in: .usdaBrandedFoods)
        #expect(plums.gramsPerMl == 0.6667)
        #expect(plums.displayName == "Key Food, Dried Plums")
        let food = try #require(BarcodeDatabase.food(from: plums))
        #expect(food.source == FoodSource(database: .usdaBrandedFoods, code: "00073296674798"))
        #expect(food.source?.label == "USDA")
    }

    @Test func aProductBecomesAFoodWithItsLabelServing() throws {
        let food = try #require(BarcodeDatabase.food(from: product("0270087808145")))
        #expect(food.name == "Sobeys Roasted Turkey")
        #expect(food.serving == ServingSize(amount: 50, unit: .g))
        #expect(food.perServing == Macros(calories: 60, protein: 10, carbs: 2, fat: 1))
        #expect(food.source == FoodSource(database: .openFoodFacts, code: "00270087808145"))
        #expect(food.barcode == "00270087808145")
        // Starts at the label's serving, in grams; also measurable in slices.
        #expect(food.startingAmount == ServingSize(amount: 50, unit: .g))
        #expect(food.units.contains(.piece))
        let twoSlices = MealFood(food: food, amount: ServingSize(amount: 2, unit: .piece))
        #expect(abs(twoSlices.macros.calories - 30) < 0.0001)

        // By the cup, through the label's own cup (250 ml = 100 g here).
        let mix = try #require(BarcodeDatabase.food(from: product("0805509083321")))
        let cup = MealFood(food: mix, amount: ServingSize(amount: 1, unit: .cup))
        #expect(abs(cup.macros.calories - 520 * 236.588 * 0.4 / 100) < 0.01)

        // A drink stays in volume units: nothing says what it weighs.
        let drink = try #require(BarcodeDatabase.food(from: product("0810953001067")))
        #expect(drink.serving == ServingSize(amount: 473, unit: .ml))
        #expect(!drink.units.contains(.g))
    }

    // MARK: - the lookup order

    /// Stands in for Open Food Facts online, counting calls.
    final class Online: @unchecked Sendable {
        var calls = 0
        let answer: OpenFoodFactsLookup.Result
        init(_ answer: OpenFoodFactsLookup.Result) { self.answer = answer }
        func callAsFunction(_ keys: [String]) async -> OpenFoodFactsLookup.Result {
            calls += 1
            return answer
        }
    }

    private func keys(_ code: String) -> [String] { Barcode.keys(for: code, symbology: .ean13) }

    @Test func theListsComeBeforeTheInternet() async throws {
        let online = Online(.notFound)
        // In both lists: Open Food Facts' Canadian label wins, and nothing goes online.
        guard case .found(let both) = await BarcodeDatabase.lookUp(keys("0000003038204"), online: online.callAsFunction)
        else { Issue.record("not found"); return }
        #expect(both.source == .openFoodFacts)
        // Canadian list has it without values: USDA's values are used.
        guard case .found(let gummies) = await BarcodeDatabase.lookUp(keys("0010700702746"), online: online.callAsFunction)
        else { Issue.record("not found"); return }
        #expect(gummies.source == .usdaBrandedFoods)
        #expect(online.calls == 0)
    }

    @Test func theInternetIsAskedOnlyWhenTheListsHaveNothing() async throws {
        let unlisted = keys("5901234123457")
        let silent = Online(.notFound)
        #expect(await BarcodeDatabase.lookUp(unlisted, online: silent.callAsFunction) == .notFound(problems: []))
        #expect(silent.calls == 1)

        let offline = Online(.failed("No internet connection."))
        #expect(await BarcodeDatabase.lookUp(unlisted, online: offline.callAsFunction)
                == .notFound(problems: ["No internet connection."]))

        let found = try product("0270087808145")
        let online = Online(.found(found))
        #expect(await BarcodeDatabase.lookUp(unlisted, online: online.callAsFunction) == .found(found))

        // Listed without values here and not online: said, with its name.
        guard case .noValues(let bread, let problems) = await BarcodeDatabase.lookUp(
            ["00000000001107"], online: silent.callAsFunction) else { Issue.record("expected noValues"); return }
        #expect(bread.name == "Pain au levain")
        #expect(problems.isEmpty)
    }

    @Test func aProductWithoutValuesIsNotAFood() throws {
        let list = try #require(Self.list(.openFoodFacts))
        let noValues = try #require(try list.product(forKey: "00000000001107"))
        #expect(noValues.per100 == nil)
        #expect(BarcodeDatabase.food(from: noValues) == nil)
        // An unlisted barcode (GS1's own example) isn't found.
        #expect(try list.product(forKeys: keys("5901234123457")) == nil)
    }

    // MARK: - a broken list

    /// A list in the bundled format, `perBlock` lines a block.
    static func makeList(_ lines: [String], header: [String]? = nil, perBlock: Int = 2) -> Data {
        let head = (header ?? ["# export: 2026-12-12", "# products: \(lines.count)"])
            + [BarcodeDatabase.columns.joined(separator: "\t")]
        var index = Data()
        var blocks = Data()
        for start in stride(from: 0, to: lines.count, by: perBlock) {
            let raw = Array(lines[start..<min(start + perBlock, lines.count)].map { $0 + "\n" }.joined().utf8)
            var packed = [UInt8](repeating: 0, count: raw.count + 1024)
            let n = compression_encode_buffer(&packed, packed.count, raw, raw.count, nil, COMPRESSION_ZLIB)
            index.append(contentsOf: Array(lines[start].prefix(14).utf8))
            for value in [blocks.count, n, raw.count] { index.append(contentsOf: le32(value)) }
            blocks.append(contentsOf: packed.prefix(n))
        }
        let headText = Data(head.joined(separator: "\n").utf8)
        var out = Data("FORGEBL1".utf8)
        out.append(contentsOf: le32(headText.count))
        out.append(headText)
        out.append(contentsOf: le32((lines.count + perBlock - 1) / perBlock))
        out.append(index)
        out.append(blocks)
        return out
    }

    private static func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }

    private static func row(_ code: String) -> String { code + "\tA\tB\tg\t1\t1\t1\t1\t\t\t\t\t\t" }

    @Test func aBrokenListFailsInsteadOfReadingPartly() throws {
        let rows = (1...5).map { Self.row(String(format: "%014d", $0)) }
        let good = try ProductList(data: Self.makeList(rows), source: .openFoodFacts, name: "test")
        #expect(try good.product(forKey: "00000000000004")?.name == "A")
        #expect(try good.product(forKey: "00000000000009") == nil)

        var notAList = Self.makeList(rows)
        notAList[0] = UInt8(ascii: "X")
        #expect(throws: (any Error).self) { try ProductList(data: notAList, source: .openFoodFacts, name: "test") }
        let unsorted = Self.makeList([rows[2], rows[3], rows[0], rows[1]])
        #expect(throws: (any Error).self) { try ProductList(data: unsorted, source: .openFoodFacts, name: "test") }
        let noDate = Self.makeList(rows, header: ["# products: 5"])
        #expect(throws: (any Error).self) { try ProductList(data: noDate, source: .openFoodFacts, name: "test") }

        // A damaged block is an error when it's read, never "not found".
        var damaged = Self.makeList(rows)
        damaged[damaged.count - 3] ^= 0xFF
        let opened = try ProductList(data: damaged, source: .openFoodFacts, name: "test")
        #expect(throws: (any Error).self) { try opened.product(forKey: "00000000000005") }
        let malformed = try ProductList(data: Self.makeList([rows[0], String(format: "%014d", 2) + "\tA"]),
                                        source: .openFoodFacts, name: "test")
        #expect(throws: (any Error).self) { try malformed.product(forKey: "00000000000002") }
    }

    @Test func olderFoodsDecodeWithoutABarcode() throws {
        let json = #"{"id":"6F0D7C6E-5A4B-4E0B-9C3A-1F2E3D4C5B6A","name":"Toast","serving":{"amount":1,"unit":"piece"},"perServing":{"calories":80,"protein":3,"carbs":15,"fat":1}}"#
        let food = try JSONDecoder().decode(Food.self, from: Data(json.utf8))
        #expect(food.barcode == nil)
        let source = try JSONDecoder().decode(FoodSource.self, from: Data(#"{"database":"usdaBrandedFoods","code":"00073296674798","edited":false}"#.utf8))
        #expect(source.publisher == "USDA")
    }
}

/// Open Food Facts online: its answer read by the same rules as the bundled
/// list, and the Swift port of those rules (`LabelRules`) checked against
/// `tools/barcodes/labels.py`'s own self-test cases.
struct OpenFoodFactsLookupTests {

    @Test func barcodesAreAskedForAsOpenFoodFactsFilesThem() {
        #expect(OpenFoodFactsLookup.code(forKey: "00270087808145") == "0270087808145")
        #expect(OpenFoodFactsLookup.code(forKey: "05901234123457") == "5901234123457")
        #expect(OpenFoodFactsLookup.code(forKey: "00000010012154") == "10012154")
        #expect(OpenFoodFactsLookup.code(forKey: "10012345678902") == "10012345678902")
    }

    @Test func anAnswerBecomesAProduct() throws {
        let json = #"""
        {"code":"0060383878412","status":1,"product":{"product_name":"Granola aux amandes","product_name_en":"Almond Vanilla Granola",
         "brands":"President's Choice,PC","serving_size":"1/2 cup (55 g)","serving_quantity":"55","serving_quantity_unit":"g",
         "nutriments":{"energy-kcal_100g":436.4,"proteins_100g":"10.9","carbohydrates_100g":61.8,"fat_100g":16.4},
         "data_quality_errors_tags":["en:vegan-label-but-non-vegan-ingredient"]}}
        """#
        let p = try #require(try OpenFoodFactsLookup.parse(Data(json.utf8), key: "00060383878412"))
        #expect(p.name == "Almond Vanilla Granola")
        #expect(p.brand == "President's Choice")
        #expect(p.displayName == "President's Choice Almond Vanilla Granola")
        #expect(p.per100 == Macros(calories: 436.4, protein: 10.9, carbs: 61.8, fat: 16.4))
        #expect(p.serving == 55 && p.basis == .g && p.household == "1/2 cup")
        #expect(p.gramsPerMl == 55.0 / 125)   // half of a 250 ml label cup
        #expect(p.issues.isEmpty)            // a vegan-label check isn't about the numbers
        #expect(p.source == .openFoodFacts && p.code == "00060383878412")
    }

    @Test func drinksAndPlainServingsAndFlags() throws {
        let drink = #"{"status":1,"product":{"product_name":"Cola","serving_size":"1 can (355 mL)","nutriments":{"energy-kcal_100g":42,"proteins_100g":0,"carbohydrates_100g":10.6,"fat_100g":0}}}"#
        let cola = try #require(try OpenFoodFactsLookup.parse(Data(drink.utf8), key: "00000000000001"))
        #expect(cola.basis == .ml && cola.serving == 355 && cola.household == "1 can")
        #expect(cola.pieceGrams == nil)   // a can of liquid has no weight without a density

        // No serving text: the parsed quantity and unit stand in.
        let plain = #"{"status":1,"product":{"product_name":"Bar","serving_quantity":40,"serving_quantity_unit":"g","nutriments":{"energy-kcal_100g":400,"proteins_100g":20,"carbohydrates_100g":50,"fat_100g":15,"energy_100g":1}},"code":"x"}"#
        let bar = try #require(try OpenFoodFactsLookup.parse(Data(plain.utf8), key: "00000000000002"))
        #expect(bar.serving == 40 && bar.basis == .g)

        let off = #"{"status":1,"product":{"product_name":"Odd","nutriments":{"energy-kcal_100g":500,"proteins_100g":10,"carbohydrates_100g":10,"fat_100g":2},"data_quality_errors_tags":["en:nutrition-packaging-as-sold-100g-value-total-over-105"]}}"#
        let odd = try #require(try OpenFoodFactsLookup.parse(Data(off.utf8), key: "00000000000003"))
        #expect(odd.issues == [.range, .energy])
    }

    @Test func missingProductsAndBadAnswers() throws {
        let missing = #"{"code":"5901234123457","status":0,"status_verbose":"product not found"}"#
        #expect(try OpenFoodFactsLookup.parse(Data(missing.utf8), key: "05901234123457") == nil)
        let missingV3 = #"{"code":"2960913909969","errors":[{"message":{"id":"product_not_found"}}],"result":{"id":"product_not_found"},"status":"failure","warnings":[]}"#
        #expect(try OpenFoodFactsLookup.parse(Data(missingV3.utf8), key: "02960913909969") == nil)
        let foundV3 = #"{"code":"3168930010265","errors":[],"product":{"brands":"Quaker, Cruesli","product_name":"Cruesli","nutriments":{"energy-kcal_100g":462,"proteins_100g":8.5,"carbohydrates_100g":57,"fat_100g":19}},"result":{"id":"product_found"},"status":"success"}"#
        #expect(try OpenFoodFactsLookup.parse(Data(foundV3.utf8), key: "03168930010265")?.displayName == "Quaker Cruesli")
        let empty = #"{"status":1,"product":{"nutriments":{}}}"#
        #expect(try OpenFoodFactsLookup.parse(Data(empty.utf8), key: "05901234123457") == nil)
        let named = #"{"status":1,"product":{"product_name":"Pear Halves","nutriments":{}}}"#
        let pears = try #require(try OpenFoodFactsLookup.parse(Data(named.utf8), key: "00060000256159"))
        #expect(pears.per100 == nil)
        #expect(throws: (any Error).self) { try OpenFoodFactsLookup.parse(Data("<html>".utf8), key: "1") }
        // Values but no name (Open Food Facts has such entries): named by its barcode.
        let nameless = #"{"status":1,"product":{"product_name":"","nutriments":{"energy-kcal_100g":418,"proteins_100g":5.5,"carbohydrates_100g":67,"fat_100g":14.5}}}"#
        let unnamed = try #require(try OpenFoodFactsLookup.parse(Data(nameless.utf8), key: "02999999999991"))
        #expect(unnamed.displayName == "Unnamed product 2999999999991")
        #expect(BarcodeDatabase.food(from: unnamed)?.name == "Unnamed product 2999999999991")
    }

    // The script's self-test cases (tools/barcodes/labels.py, self_test).

    @Test func servingsMatchTheScript() {
        typealias S = LabelRules.Serving
        #expect(LabelRules.parseServing("2 slices (79 g)", servingQuantity: 79) == S(amount: 79, unit: .g, household: "2 slices"))
        #expect(LabelRules.parseServing("1 cup (250 mL)", servingQuantity: 250) == S(amount: 250, unit: .ml, household: "1 cup"))
        #expect(LabelRules.parseServing("30 g", servingQuantity: 30) == S(amount: 30, unit: .g, household: ""))
        #expect(LabelRules.parseServing("1/4 de tasse (30 g)", servingQuantity: nil) == S(amount: 30, unit: .g, household: "1/4 de tasse"))
        #expect(LabelRules.parseServing("1 cup (54g) plus 125 ml Skim Milk", servingQuantity: 125) == nil)
        #expect(LabelRules.parseServing("1 portion (1 cup)", servingQuantity: nil) == nil)
        #expect(LabelRules.parseServing("33 cl", servingQuantity: nil) == S(amount: 330, unit: .ml, household: ""))
        #expect(LabelRules.parseServing("2,5 g", servingQuantity: nil) == S(amount: 2.5, unit: .g, household: ""))
        #expect(LabelRules.parseServing("5000 g", servingQuantity: nil) == nil)
    }

    @Test func householdWeightsMatchTheScript() {
        typealias W = LabelRules.Weights
        func w(_ text: String, _ amount: Double, _ unit: ServingUnit = .g, cup: Double = LabelRules.canadianCupMl) -> W {
            LabelRules.householdWeights(text, amount: amount, unit: unit, cupMl: cup)
        }
        #expect(w("2 slices", 79) == W(pieceGrams: 39.5, pieceName: "slice"))
        #expect(w("1 cup", 57) == W(gramsPerMl: 57.0 / 250))
        #expect(w("2 c. à soupe", 32) == W(gramsPerMl: 32.0 / 30))
        #expect(w("1/4 de tasse", 30) == W(gramsPerMl: 30.0 / 62.5))
        #expect(w("0.2 bag", 50) == W(pieceGrams: 250, pieceName: "bag"))
        #expect(w("1/6 of package", 85) == W(pieceGrams: 510, pieceName: "package"))
        #expect(w("1 portion", 30) == W())
        #expect(w("2.5 cm cube", 30) == W())
        #expect(w("3 cookies", 30) == W(pieceGrams: 10, pieceName: "cookie"))
        #expect(w("2 large eggs", 100) == W(pieceGrams: 50, pieceName: "large egg"))
        #expect(w("4 tranches", 100) == W(pieceGrams: 25, pieceName: "tranche"))
        #expect(w("1 bottle", 500, .ml) == W())
        #expect(w("½ cup", 62.5) == W(gramsPerMl: 0.5))
        #expect(w("1 cup", 60, cup: LabelRules.usCupMl) == W(gramsPerMl: 0.25))
        #expect(w("1 ONZ", 28) == W())
        #expect(w("8 OZA", 240) == W(gramsPerMl: 240.0 / (8 * 29.5735)))
        #expect(w("amount per serving", 30) == W())
        #expect(w("50 GRM", 50) == W())
        #expect(w("1 NONE", 50) == W())
        #expect(w("13 pieces | about", 26) == W(pieceGrams: 2))
        #expect(w("1/4 cup dry", 45, cup: LabelRules.usCupMl) == W(gramsPerMl: 0.75))
        #expect(w("5 ea", 60) == W(pieceGrams: 12))
        #expect(w("1 cube de", 30) == W(pieceGrams: 30, pieceName: "cube"))
        #expect(w("2 Cookies", 30) == W(pieceGrams: 15, pieceName: "cookie"))
    }

    /// Scanned Food re-checks the values as they're fixed.
    @Test func typedValuesAreCheckedPerServing() {
        let fifty = ServingSize(amount: 50, unit: .g)
        // 4/4/9 says 60 cal; 200 is off, and fixing it clears the warning.
        #expect(LabelRules.issues(Macros(calories: 200, protein: 10, carbs: 2, fat: 1), in: fifty) == [.energy])
        #expect(LabelRules.issues(Macros(calories: 60, protein: 10, carbs: 2, fat: 1), in: fifty).isEmpty)
        // 60 g of protein in 50 g is impossible; by the cup it can't be told.
        #expect(LabelRules.issues(Macros(calories: 240, protein: 60, carbs: 0, fat: 0), in: fifty) == [.range])
        #expect(LabelRules.issues(Macros(calories: 240, protein: 60, carbs: 0, fat: 0),
                                  in: ServingSize(amount: 1, unit: .cup)).isEmpty)
        #expect(FoodSource(database: .openFoodFacts, code: "1", edited: true).valuesNote
                == "Changed from Open Food Facts\u{2019} values")
        #expect(FoodSource(database: .canadianNutrientFile, code: "1", edited: true).valuesNote
                == "Changed from Health Canada\u{2019}s values")
    }

    @Test func basesAndIssuesMatchTheScript() {
        #expect(LabelRules.basis(fromQuantity: "355 mL") == .ml && LabelRules.basis(fromQuantity: "2 L") == .ml)
        #expect(LabelRules.basis(fromQuantity: "500 g") == .g && LabelRules.basis(fromQuantity: "") == .g)
        #expect(LabelRules.issues(kcal: 100, protein: 10, carbs: 10, fat: 2, tags: []) == [])
        #expect(LabelRules.issues(kcal: 500, protein: 10, carbs: 10, fat: 2,
                                  tags: ["en:vegan-label-but-non-vegan-ingredient"]) == [.energy])
        #expect(LabelRules.issues(kcal: 100, protein: 120, carbs: 0, fat: 0, tags: []) == [.range, .energy])
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-100g-value-over-105-sodium") == nil)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-100g-value-over-105-proteins") == .range)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-100g-value-total-over-105") == .range)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-serving-energy-value-in-kcal-does-not-match-value-in-kj") == .energy)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-prepared-100g-energy-value-in-kcal-does-not-match-value-in-kj") == nil)
        #expect(LabelRules.issue(forTag: "en:nutrition-data-per-serving-missing-serving-size") == .serving)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-100g-sugars-plus-starch-greater-than-carbohydrates") == .carbs)
        #expect(LabelRules.issue(forTag: "en:nutrition-packaging-as-sold-serving-saturated-fat-greater-than-fat") == .fat)
        #expect(LabelRules.issue(forTag: "en:mutually-exclusive-tags-for-categories-dairies-and-labels-vegan") == nil)
    }
}

/// Scanned foods in the library: found again by barcode, saved once.
final class BarcodeLibraryTests {
    private let suiteName = "ForgeTests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: suiteName)! }
    deinit { defaults.removePersistentDomain(forName: suiteName) }

    @Test func aFoodMadeAfterAScanIsFoundByTheNextScan() {
        let vm = MealPlanViewModel(userDefaults: defaults)
        let key = "00062639384821"
        #expect(vm.food(barcodeKeys: [key]) == nil)
        let food = vm.createFood(name: "Kettle Cooked Peanuts", serving: ServingSize(amount: 75, unit: .g),
                                 perServing: Macros(calories: 440, protein: 18, carbs: 12, fat: 36), barcode: key)
        #expect(vm.food(barcodeKeys: Barcode.keys(for: "062639384821", symbology: .ean13))?.id == food.id)
        // Kept across launches.
        let reloaded = MealPlanViewModel(userDefaults: defaults)
        #expect(reloaded.food(barcodeKeys: [key])?.name == "Kettle Cooked Peanuts")
    }

    /// A food saved from an earlier scan, scanned again and fixed in Scanned
    /// Food: the same food is updated (and its meals), never a second copy.
    @Test func fixingAScannedFoodUpdatesItInPlace() throws {
        let vm = MealPlanViewModel(userDefaults: defaults)
        vm.startTargetsIfNeeded(weightLbs: 150, heightCm: 68 * 2.54)
        let list = try #require(BarcodeTests.list(.openFoodFacts))
        let product = try #require(try list.product(forKey: "00270087808145"))
        let first = vm.saveScannedFood(try #require(BarcodeDatabase.food(from: product)))
        vm.saveMeal(Meal(name: "Lunch", foods: [MealFood(food: first, amount: ServingSize(amount: 50, unit: .g))]), at: 0)

        var fixed = first
        fixed.perServing.carbs = 3
        fixed.source?.edited = true
        let saved = vm.saveScannedFood(fixed)
        #expect(saved.id == first.id)
        #expect(vm.library.filter { $0.barcode == "00270087808145" }.count == 1)
        #expect(vm.food(id: first.id)?.perServing.carbs == 3)
        #expect(vm.food(id: first.id)?.source?.label == "Based on Open Food Facts")
        #expect(vm.meals[0]?.foods.first?.perServing.carbs == 3)

        // A fresh copy of the same product (another scan) updates it too.
        let again = vm.saveScannedFood(try #require(BarcodeDatabase.food(from: product)))
        #expect(again.id == first.id)
        #expect(vm.library.count == 1)
        // Its listed problems can be found again from the saved source.
        #expect(BarcodeDatabase.listedProduct(saved.source)?.name == "Roasted Turkey")
    }

    @Test func aScannedProductIsSavedOnce() throws {
        let vm = MealPlanViewModel(userDefaults: defaults)
        let list = try #require(BarcodeTests.list(.openFoodFacts))
        let product = try #require(try list.product(forKey: "00270087808145"))
        let first = vm.saveDatabaseFood(try #require(BarcodeDatabase.food(from: product)))
        let second = vm.saveDatabaseFood(try #require(BarcodeDatabase.food(from: product)))
        #expect(first.id == second.id)
        #expect(vm.library.filter { $0.barcode == "00270087808145" }.count == 1)
        #expect(vm.food(barcodeKeys: ["00270087808145"])?.id == first.id)
    }
}
