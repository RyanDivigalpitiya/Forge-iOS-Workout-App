import Foundation
import Testing
@testable import Forge

/// Covers the bundled copy of Health Canada's Canadian Nutrient File: that the
/// app's asset loads whole, search finds foods the way people type them, and a
/// pick becomes a food measurable by weight, volume and pieces. Also the
/// Edit Entry draft that keeps Health Canada's values exact until changed.
struct FoodDatabaseTests {

    /// Loaded once from the app's own asset (the test host is Forge).
    static let entries: [FoodDatabase.Entry] = (try? FoodDatabase.loadEntries()) ?? []

    private func entry(_ code: Int) -> FoodDatabase.Entry? {
        Self.entries.first { $0.code == code }
    }

    private func search(_ query: String, excluding codes: Swift.Set<String> = []) -> [FoodDatabase.Entry] {
        FoodDatabase.search(query, in: Self.entries, excluding: codes)
    }

    // MARK: - the bundled list

    @Test func theBundledListLoadsEveryFood() throws {
        let loaded = try FoodDatabase.loadEntries()
        #expect(loaded.count == 5993)
        #expect(Swift.Set(loaded.map(\.code)).count == loaded.count)
    }

    @Test func entriesCarryHealthCanadasValuesAndMeasures() throws {
        let chicken = try #require(entry(842))
        #expect(chicken.name == "Chicken, broiler, breast, meat, roasted")
        #expect(chicken.nameFr == "Poulet à griller, poitrine, viande, rôti")
        #expect(chicken.per100g == Macros(calories: 165, protein: 31.02, carbs: 0, fat: 3.57))
        #expect(chicken.pieces == [FoodDatabase.Piece(name: "breast", grams: 172)])
        #expect(chicken.volumes.first?.form == "chopped or diced")

        let egg = try #require(entry(125))
        #expect(egg.pieces.first == FoodDatabase.Piece(name: "large egg", grams: 52.61))
        #expect(egg.pieces.count == 6)
        #expect(egg.volumes.first == FoodDatabase.Volume(form: "", gramsPerMl: 1.02705))

        // An extreme size listed first gives way to a medium one.
        let banana = try #require(entry(1704))
        #expect(banana.pieces.first?.name == "medium (18cm to 20cm long)")
    }

    @Test func aBrokenListFailsInsteadOfLoadingPartly() {
        let threeValues = #"{"edition":"2026","foods":[{"c":1,"n":"A","nf":"A","m":[1,2,3]}]}"#
        #expect(throws: (any Error).self) { try FoodDatabase.decodeEntries(Data(threeValues.utf8)) }
        let empty = #"{"edition":"2026","foods":[]}"#
        #expect(throws: (any Error).self) { try FoodDatabase.decodeEntries(Data(empty.utf8)) }
    }

    // MARK: - search

    @Test func everydayFoodsRankFirst() {
        // Basic foods before prepared ones that share their words.
        #expect(search("chicken breast").first?.code == 842)
        #expect(search("egg").prefix(3).allSatisfy { $0.name.hasPrefix("Egg, chicken") })
        #expect(search("bananas").first?.code == 1704)
        // A one-word category in front ("Grains, rice, …") doesn't sink a food.
        #expect(search("rice").prefix(5).allSatisfy { $0.name.hasPrefix("Grains, rice") })
        #expect(search("oatmeal").first?.name.hasPrefix("Cereal, hot, oats (oatmeal)") == true)
        #expect(search("honey").first?.name.hasPrefix("Sweets, honey") == true)
        // A prepared word is fine when it's what was typed.
        #expect(search("steak").prefix(3).allSatisfy { $0.name.hasPrefix("Beef") || $0.name.hasPrefix("Pork") })
        #expect(search("tomato sauce").first?.name.hasPrefix("Tomato sauce") == true)
    }

    @Test func wordsMatchInAnyOrderAndAsWordStarts() {
        #expect(search("chicken breast roasted").first?.code == 842)
        #expect(search("breast chick roast").contains { $0.code == 842 })
        #expect(search("bananas").contains { $0.code == 1704 })
    }

    @Test func frenchNamesAccentsAndLigaturesMatch() {
        #expect(search("oeuf cru entier").contains { $0.code == 125 })
        #expect(search("Œufs entiers").contains { $0.code == 125 })
        #expect(search("poulet rôti poitrine").contains { $0.code == 842 })
        #expect(search("POULET ROTI POITRINE").contains { $0.code == 842 })
    }

    @Test func savedFoodsAndTooShortQueriesAreLeftOut() {
        #expect(!search("egg", excluding: ["125"]).contains { $0.code == 125 })
        #expect(search("e").isEmpty)
        #expect(search("  ").isEmpty)
        #expect(search("zzzqqq").isEmpty)
        #expect(search("rice").count <= 40)
    }

    // MARK: - picking a food

    @Test func aPickBecomesAFoodPer100gWithItsWeights() throws {
        let chicken = FoodDatabase.food(from: try #require(entry(842)))
        #expect(chicken.serving == ServingSize(amount: 100, unit: .g))
        #expect(chicken.perServing == Macros(calories: 165, protein: 31.02, carbs: 0, fat: 3.57))
        #expect(chicken.weights?.perPiece == 172)
        #expect(chicken.weights?.pieceName == "breast")
        #expect(chicken.source == FoodSource(database: .canadianNutrientFile, code: "842"))
        #expect(chicken.units == ServingUnit.allCases)
        #expect(chicken.startingAmount == ServingSize(amount: 100, unit: .g), "grams first, not pieces")
        let oneBreast = MealFood(food: chicken, amount: ServingSize(amount: 1, unit: .piece))
        #expect(abs(oneBreast.macros.calories - 165 * 1.72) < 0.0001)

        let egg = try #require(entry(125))
        let jumbo = try #require(egg.pieces.first { $0.name == "jumbo egg" })
        let picked = FoodDatabase.food(from: egg, piece: jumbo)
        #expect(picked.weights?.perPiece == 66.06)
    }

    @Test func aFoodWithNoMeasuresIsWeighedOnly() throws {
        let bare = try #require(Self.entries.first { $0.pieces.isEmpty && $0.volumes.isEmpty })
        let food = FoodDatabase.food(from: bare)
        #expect(food.weights == nil)
        #expect(food.units == [.g, .oz])
        #expect(food.startingAmount == ServingSize(amount: 100, unit: .g))
    }

    // MARK: - Edit Entry keeps Health Canada's values exact

    @Test func untouchedValuesFollowTheServingAndStayExact() throws {
        let chicken = FoodDatabase.food(from: try #require(entry(842)))
        var draft = AddFoodSheet.EntryDraft(food: chicken)
        #expect(draft.values == [165, 31, 0, 4])
        draft.setServing(ServingSize(amount: 1, unit: .piece))
        draft.valuesChanged()
        #expect(draft.values == [284, 53, 0, 6])
        #expect(abs(draft.savedMacros.protein - 31.02 * 1.72) < 0.0001)
        #expect(draft.savedSource?.edited == false)
    }

    @Test func movingAMacroWheelMakesTheValuesTheUsers() throws {
        let chicken = FoodDatabase.food(from: try #require(entry(842)))
        var draft = AddFoodSheet.EntryDraft(food: chicken)
        draft.values[1] = 30
        draft.valuesChanged()
        #expect(draft.savedMacros == Macros(calories: 165, protein: 30, carbs: 0, fat: 4))
        #expect(draft.savedSource?.edited == true)
        #expect(draft.savedSource?.label == "Based on Health Canada")
        // From then on a new serving leaves the values alone, as for any food.
        draft.setServing(ServingSize(amount: 200, unit: .g))
        #expect(draft.values == [165, 30, 0, 4])
    }

    @Test func aServingInAUnitTheFoodCantConvertToDropsTheExactValues() throws {
        let bare = FoodDatabase.food(from: try #require(Self.entries.first { $0.pieces.isEmpty && $0.volumes.isEmpty }))
        var draft = AddFoodSheet.EntryDraft(food: bare)
        draft.setServing(ServingSize(amount: 1, unit: .piece))
        #expect(draft.exact == nil)
        #expect(draft.savedSource?.edited == true)
    }

    @Test func aUsersOwnFoodKeepsItsValuesWhenTheServingChanges() {
        let own = Food(name: "Oats", serving: ServingSize(amount: 0.5, unit: .cup),
                       perServing: Macros(calories: 150, protein: 5, carbs: 27, fat: 3))
        var draft = AddFoodSheet.EntryDraft(food: own)
        draft.setServing(ServingSize(amount: 1, unit: .cup))
        #expect(draft.values == [150, 5, 27, 3])
        #expect(draft.savedSource == nil)
    }
}
