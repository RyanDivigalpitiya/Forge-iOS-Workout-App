# Health Canada's Canadian Nutrient File, bundled

Meal Plans' Add Food searches a copy of Health Canada's Canadian Nutrient File (CNF) that ships inside the app, so search works offline and nothing leaves the phone. `build_cnf_bundle.py` makes that copy from Health Canada's own CSV files: it keeps each food's English and French names, Health Canada's alternate names (for search), its food group, calories / protein / carbohydrate / fat per 100 g, and the household measures that give it a weight per piece ("1 large egg" = 52.61 g) or per millilitre ("250 ml slices" = 158.503 g).

Output: `Forge/Assets.xcassets/CanadianNutrientFile.dataset/cnf.json` (one food per line, so a new edition diffs readably). Never edit it by hand; change the script and rebuild.

## Rebuilding

The 2026 edition (published 2026-05-14) is on the Open Government Portal: https://open.canada.ca/data/en/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109 (resource "CNF 2026 – All files – Data", `cnf_fcen_all-files-data_2026.zip`).

```bash
mkdir -p /tmp/cnf && cd /tmp/cnf
curl -sSL -o cnf.zip 'https://open.canada.ca/data/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109/resource/019f2a90-e3a9-489d-b6e1-f74f4ba1d006/download/cnf_fcen_all-files-data_2026.zip'
unzip -o cnf.zip '*.csv' -d x
cd <repo root>
python3 -I tools/cnf/build_cnf_bundle.py /tmp/cnf/x
```

The script stops with an error rather than writing a partial file (a food missing one of the four values, fewer than 5,000 foods). It prints the measure labels it skipped: "food guide serving" measures (they repeat another measure of the same food) and labels that aren't a usable amount ("06-Jan", "8-14 seeds", "2 oz cocktail").

For a new edition, update `EDITION` and `PUBLISHED` in the script, the credit in `FoodDatabase.attribution` and `MealDataSourcesView`, and rerun `FoodDatabaseTests` (it checks the food count and a few known foods).

## Licence

Canadian Nutrient File, Health Canada, 2026. Contains information licensed under the Open Government Licence – Canada (https://open.canada.ca/en/open-government-licence-canada). Commercial use is allowed. The app credits it under Add Food's results and in Settings → Sources, uses no Government of Canada logo, and doesn't suggest Health Canada endorses it. Health Canada asks that its nutrient values not be modified (expressing them in another serving size is fine), so a food whose values the user changes in Edit Entry is marked "Based on Health Canada".
