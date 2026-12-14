import SwiftUI
import UniformTypeIdentifiers

/// Settings → Sources: where Meal Plans' numbers come from. Health Canada's
/// licence asks for this credit and a link to the licence; Open Food Facts'
/// (the ODbL) for its notice, links, and the bundled product list itself on
/// offer; USDA asks to be cited; the calorie formula is cited so the targets
/// can be checked.
struct MealDataSourcesView: View {
    @EnvironmentObject var settings: GlobalSettings

    private static let mifflinURL = URL(string: "https://doi.org/10.1093/ajcn/51.2.241")!

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Canadian Nutrient File, Health Canada, 2026")
                        .fontWeight(.bold)
                    Text("Contains information licensed under the Open Government Licence \u{2013} Canada.")
                }
                .foregroundColor(.white)
                .listRowBackground(GlobalSettings.shared.bgColor)
                Link("Open Government Licence \u{2013} Canada", destination: FoodDatabase.licenceURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
                Link("The Canadian Nutrient File on open.canada.ca", destination: FoodDatabase.datasetURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
            } header: {
                Text("Foods")
            } footer: {
                Text("Add Food searches a copy of Health Canada\u{2019}s 5,993 foods kept on this phone, so nothing you search leaves it. Forge isn\u{2019}t affiliated with or endorsed by Health Canada. A food whose calories or macros you change in Edit Entry is marked \u{201C}Based on Health Canada\u{201D}.")
                    .foregroundColor(GlobalSettings.shared.editorDarkGray)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Open Food Facts, products sold in Canada")
                        .fontWeight(.bold)
                    Text(BarcodeDatabase.attribution)
                }
                .foregroundColor(.white)
                .listRowBackground(GlobalSettings.shared.bgColor)
                Link("Open Food Facts", destination: BarcodeDatabase.siteURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
                Link("Open Database License (ODbL)", destination: BarcodeDatabase.licenceURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
                ShareLink(item: BundledProductList(),
                          preview: SharePreview("Open Food Facts \u{2013} products sold in Canada")) {
                    Label("Share the Product List", systemImage: "square.and.arrow.up")
                }
                .foregroundColor(settings.fgColor)
                .listRowBackground(GlobalSettings.shared.bgColor)
                VStack(alignment: .leading, spacing: 6) {
                    Text("USDA FoodData Central, branded foods")
                        .fontWeight(.bold)
                    Text("U.S. Department of Agriculture, Agricultural Research Service. FoodData Central. Public domain.")
                }
                .foregroundColor(.white)
                .listRowBackground(GlobalSettings.shared.bgColor)
                Link("fdc.nal.usda.gov", destination: BarcodeDatabase.usdaURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
            } header: {
                Text("Packaged Foods")
            } footer: {
                Text(packagedFootnote)
                    .foregroundColor(GlobalSettings.shared.editorDarkGray)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Daily calories use the Mifflin\u{2013}St Jeor equation (the version for men, with age 30 and an activity factor of 1.55), then add or take away 500 calories a day for each pound a week of your goal, never going below 1,500.")
                    Text("Mifflin MD, St Jeor ST, Hill LA, Scott BJ, Daugherty SA, Koh YO. A new predictive equation for resting energy expenditure in healthy individuals. Am J Clin Nutr. 1990;51(2):241\u{2013}247.")
                        .font(.footnote)
                        .foregroundColor(GlobalSettings.shared.editorDarkGray)
                }
                .foregroundColor(.white)
                .listRowBackground(GlobalSettings.shared.bgColor)
                Link("doi.org/10.1093/ajcn/51.2.241", destination: Self.mifflinURL)
                    .foregroundColor(settings.fgColor)
                    .listRowBackground(GlobalSettings.shared.bgColor)
            } header: {
                Text("Calorie Targets")
            } footer: {
                Text("Meal Plans is a planning aid, not medical or dietary advice.")
                    .foregroundColor(GlobalSettings.shared.editorDarkGray)
            }
        }
        .scrollContentBackground(.hidden)
        .background(.black)
        .navigationTitle("Sources")
        .navigationBarTitleTextColor(settings.fgColor)
    }

    private var packagedFootnote: String {
        var lists: [String] = []
        var problems: [String] = []
        for slot in BarcodeDatabase.slots {
            switch slot {
            case .open(let list):
                let date = BarcodeScanStage.exportDateText(list.exportDate)
                switch list.source {
                case .openFoodFacts:
                    lists.append("Open Food Facts\u{2019} \(list.count.formatted()) products sold in Canada (exported \(date))")
                case .usdaBrandedFoods:
                    lists.append("USDA\u{2019}s \(list.count.formatted()) US branded foods (released \(date))")
                case .canadianNutrientFile:
                    break
                }
            case .failed(_, let message):
                problems.append(message)
            }
        }
        let kept = lists.isEmpty ? "" : "Scan Barcode looks up copies of " + lists.joined(separator: " and ")
            + ", kept on this phone; they update with the app. "
        return kept + problems.map { $0 + " " }.joined()
            + "A barcode neither has is looked up on Open Food Facts online, which receives only the barcode. Open Food Facts\u{2019} contributors are volunteers: check a product\u{2019}s numbers against its label. Their list is shared under the same licence, and Share sends the copy this phone has. Forge isn\u{2019}t affiliated with or endorsed by Open Food Facts or USDA."
    }
}

/// The bundled Open Food Facts list as a file, so it can be shared as the
/// ODbL asks of a database made from theirs.
private struct BundledProductList: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .utf8TabSeparatedText) { _ in
            try BarcodeDatabase.openFoodFactsText()
        }
        .suggestedFileName("open-food-facts-canada.tsv")
    }
}
