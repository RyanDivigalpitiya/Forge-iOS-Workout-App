import Foundation
import Testing
@testable import Forge

/// Barcode scanning: reading a barcode the way packages print it (UPC-A,
/// EAN-13, UPC-E, EAN-8), the bundled copy of Open Food Facts' Canadian
/// products and how a product becomes a food, and finding a scanned food
/// again in the library.
struct BarcodeTests {

    /// Loaded once from the app's own asset (the test host is Forge).
    static let index: BarcodeDatabase.Index? = try? BarcodeDatabase.loadIndex()

    private func product(_ code: String) throws -> BarcodeDatabase.Product {
        let index = try #require(Self.index)
        let keys = Barcode.keys(for: code, symbology: .ean13)
        return try #require(index.product(forKeys: keys))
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

    // MARK: - the bundled list

    @Test func theBundledListLoads() throws {
        let index = try BarcodeDatabase.loadIndex()
        #expect(index.count > 120_000)
        #expect(index.exportDate == "2026-12-12")
        // Every line is a product it can find.
        for i in stride(from: 0, to: index.count, by: 997) {
            let line = index.line(at: i)
            let code = String(line.prefix(14))
            #expect(index.product(forKey: code)?.code == code)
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

        let drink = try product("0810953001067")
        #expect(drink.basis == .ml)
        #expect(drink.servingText == "1 can (473 ml)")

        let mix = try product("0805509083321")
        #expect(mix.gramsPerMl == 0.4)

        let flagged = try product("0000000004139")
        #expect(flagged.issues == [.energy])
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

    @Test func aProductWithoutValuesIsNotAFood() throws {
        let index = try #require(Self.index)
        let noValues = try #require(index.product(forKey: "00000000001107"))
        #expect(noValues.per100 == nil)
        #expect(BarcodeDatabase.food(from: noValues) == nil)
        // An unlisted barcode (GS1's own example) isn't found.
        #expect(index.product(forKeys: Barcode.keys(for: "5901234123457", symbology: .ean13)) == nil)
    }

    @Test func aBrokenListFailsInsteadOfLoadingPartly() {
        let header = "# export: 2026-12-12\n# products: 2\n" + BarcodeDatabase.columns.joined(separator: "\t") + "\n"
        let row = { (code: String) in code + "\tA\tB\tg\t1\t1\t1\t1\t\t\t\t\t\t" }
        let good = header + row("00000000000001") + "\n" + row("00000000000002") + "\n"
        #expect((try? BarcodeDatabase.makeIndex(Array(good.utf8)))?.count == 2)
        let unsorted = header + row("00000000000002") + "\n" + row("00000000000001") + "\n"
        #expect(throws: (any Error).self) { try BarcodeDatabase.makeIndex(Array(unsorted.utf8)) }
        let short = header + row("00000000000001") + "\n"
        #expect(throws: (any Error).self) { try BarcodeDatabase.makeIndex(Array(short.utf8)) }
        let missingField = header + "00000000000001\tA\n" + row("00000000000002") + "\n"
        #expect(throws: (any Error).self) { try BarcodeDatabase.makeIndex(Array(missingField.utf8)) }
        let otherColumns = "# export: 2026-12-12\n# products: 0\ncode\tname\n"
        #expect(throws: (any Error).self) { try BarcodeDatabase.makeIndex(Array(otherColumns.utf8)) }
    }

    @Test func olderFoodsDecodeWithoutABarcode() throws {
        let json = #"{"id":"6F0D7C6E-5A4B-4E0B-9C3A-1F2E3D4C5B6A","name":"Toast","serving":{"amount":1,"unit":"piece"},"perServing":{"calories":80,"protein":3,"carbs":15,"fat":1}}"#
        let food = try JSONDecoder().decode(Food.self, from: Data(json.utf8))
        #expect(food.barcode == nil)
        let source = try JSONDecoder().decode(FoodSource.self, from: Data(#"{"database":"openFoodFacts","code":"00270087808145","edited":false}"#.utf8))
        #expect(source.publisher == "Open Food Facts")
    }
}

/// Scanned foods in the library: found again by barcode, saved once.
final class BarcodeLibraryTests {
    private let suiteName = "ForgeTests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: suiteName)! }
    deinit { defaults.removePersistentDomain(forName: suiteName) }

    @MainActor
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

    @MainActor
    @Test func aScannedProductIsSavedOnce() throws {
        let vm = MealPlanViewModel(userDefaults: defaults)
        let index = try #require(BarcodeTests.index)
        let product = try #require(index.product(forKey: "00270087808145"))
        let food = try #require(BarcodeDatabase.food(from: product))
        let first = vm.saveDatabaseFood(food)
        let second = vm.saveDatabaseFood(try #require(BarcodeDatabase.food(from: product)))
        #expect(first.id == second.id)
        #expect(vm.library.filter { $0.barcode == "00270087808145" }.count == 1)
        #expect(vm.food(barcodeKeys: ["00270087808145"])?.id == first.id)
    }
}
