import SwiftUI

/// Settings → Sources: where Meal Plans' numbers come from. Health Canada's
/// licence asks for this credit and a link to the licence; the calorie
/// formula is cited so the targets can be checked.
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
}
