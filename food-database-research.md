# Food database research — Meal Plans' Add Food search

Research done 2026-12-13 for hooking Add Food's search up to a food database. Seven researchers covered 37 candidates, two fact-checkers tried to refute the claims a choice hinges on (96 checks: 89 confirmed, 6 corrected, 3 unverifiable), and a final critic closed gaps and ranked the options. Every price, limit and licence term below comes from the provider's own current page; the keyless APIs were called for real (no accounts, no keys, generic User-Agent).

## Recommendation

**Bundle Health Canada's Canadian Nutrient File 2026 inside the app for everyday foods, then add Open Food Facts as an online search for Canadian packaged products.** No key, no server, no money, and commercial use is allowed by both licences.

- **Step 1 — Canadian Nutrient File (CNF) 2026, bundled.** 5,993 generic foods with English and French names, calories/protein/carbs/fat per 100 g, and 21,206 household measures given in grams ("1 large egg" = 52.61 g, "1 breast" = 172 g, "250 ml" of cooked rice = 166.948 g). Trimmed to what Forge needs it is about 1.0–1.3 MB on the device and about 260–290 KB added to the download. Search works offline, nothing leaves the phone, and the App Store privacy label doesn't change.
- **Step 2 — Open Food Facts (OFF), live.** The only free source with Canadian packaged products: 131,965 products tagged Canada, 86% with all four macros. Keyless. Search runs when you submit, not while typing (OFF allows 10 searches a minute per user). Results are labelled "Open Food Facts", failures show as errors, and the ODbL licence notice goes on the search screen.
- **Not now:** every commercial API (FatSecret, Nutritionix, Edamam, Spoonacular and others) needs a secret key, so it would have to go through the Forge server, which is a Quick Tunnel today. Most also forbid keeping their data in a saved food library, which is what Add Food does. USDA FoodData Central is free and public domain, but its API key can't go in the app, and its packaged foods are US-only.

## What changed since anyone last looked: CNF 2026

Health Canada published a new Canadian Nutrient File on **2026-05-14**, the first since 2015 (11 years). It has 5,993 foods, up from 5,690. New Health Canada lab sampling of Canadian products covers cheese, chicken strips, cookies, crackers, flatbreads, frozen entrées, frozen pizza and plant-based drinks. Measures are now published directly in grams.

It comes as a download only (a 26.7 MB zip of CSVs, or each table as its own CSV on open.canada.ca). Health Canada's online API still serves the **2015** data, has no search endpoint (only "list everything" and "look up by code"), and is described as an "interim measure… while we work toward providing a more user-friendly way to access the CNF 2026 dataset", with no date. So the API is not something to build on; bundling the 2026 files is.

Sample values per 100 g, 2026 (2015 API in brackets): 2% milk 47 kcal, 3.31 g protein, 4.38 g carbs, 1.839 g fat (50 / 3.3 / 4.8 / 1.98); raw egg 152 / 12.268 / 0.793 / 10.608 (145 / 11.80 / 0.98 / 10.01).

## Comparison

| Source | Everyday foods | Canadian packaged | Key in app? | Cost | Can Forge keep a saved copy? | Verdict |
|---|---|---|---|---|---|---|
| **Health Canada CNF 2026 (bundled)** | 5,993, EN + FR, metric measures | Barely (a few cereals, PC items) | No key | Free, commercial OK | Yes (OGL-Canada) | **Use — step 1** |
| **Open Food Facts (live)** | Poor (packaged only) | 131,965 products, 86% complete | No key | Free, commercial OK | Yes, with attribution (ODbL) | **Use — step 2** |
| Open Food Facts (bundled Canada extract) | Poor | Same, offline | No key | Free | Yes, but the bundled file must be shared under ODbL | Later, if live OFF is unreliable |
| USDA FoodData Central (bundled) | 8,217 (US samples), English only | None | No key | Free, public domain | Yes | Optional add-on (~3,345 foods CNF lacks) |
| USDA FoodData Central (live API) | Same + US branded | None (US and NZ only) | Secret key, needs server | Free | Yes | No |
| Health Canada CNF API (2015) | 5,690, old values | No | No key | Free | Yes | No — stale, no search, "interim" |
| FatSecret Premier (region CA) | Large | Yes: PC, No Name, Tim Hortons, chains | Secret + IP allow-list, needs server | Price on request | Only IDs beyond 24 h unless permitted in writing | Revisit after the server upgrade |
| FatSecret Basic / Premier Free | Large | US data only | Needs server | Free | Only IDs beyond 24 h | No |
| Nutritionix (Syndigo) | Large | Weak; Canadian restaurant chains yes | Secret, needs server | From US$499/mo (billed yearly) | Caching "strictly prohibited" | No |
| Edamam | Large | Not documented | Exposed key | From US$14/mo; US$69 to keep macros | Only some fields; net carbs only | No |
| Spoonacular | ~2,600 ingredients | US only | Secret, needs server | Free 50 points/day, then US$29+/mo | Max 1 hour cache | No |
| OpenNutrition (dataset) | Large, US-centric | Almost none | No key | Free | Yes (ODbL) | No — values are AI-generated; attribution on every screen |
| API Ninjas, Chomp, Passio, Calorie API, CalorieKing | Varies | Not stated or none | Secret keys | US$25–$599/mo | Mostly no or ≤ 30 days | No |

## Canadian options in full

Ryan asked specifically about Canadian government data. Here is everything that exists, checked against current pages:

- **Canadian Nutrient File 2026** (Health Canada): the real one. See above. Licence: Open Government Licence – Canada, commercial use allowed "without further permission".
- **Canadian Nutrient File API** (Health Canada): 2015 data, no search, interim. Not usable as a dependency.
- **Nutrient Value of Some Common Foods** (Health Canada, 2008): a small subset of the CNF with one measure per food. CNF 2026 supersedes it.
- **Table of Reference Amounts / Nutrition Facts rules** (Health Canada): not a food database, but it tells the importer how Canadian labels state a serving — a household measure with the metric amount in brackets ("1 cup (250 mL)", "2 slices (60 g)"). Take the bracketed amount.
- **No government source covers packaged or branded foods.** Health Canada's sodium and label monitoring publishes only category averages; Statistics Canada's nutrition-survey files need an approved research project.
- **University of Toronto FLIP**: the most complete Canadian packaged-food database, but its terms say it is "not intended for… commercial product lookups… or commercial or for-profit applications".
- **GS1 Canada ECCnet**: the industry's bilingual registry of Canadian labels; subscription-only, for retailers and distributors, no licence for consumer apps.
- **Québec**: no provincial food-composition table (Québec uses the CNF). The Université Laval product directory is for dietitians only.
- **Grocers and chains** (Loblaw/PC, Tim Hortons): their sites are licensed for personal, non-commercial use only.
- **Canadian coverage of the others:** Open Food Facts is the only free source with real Canadian products. USDA's branded foods cover the US and New Zealand only. FatSecret has a genuine Canadian dataset (with French), but only on paid Premier. Nutritionix has no Canada region but lists Canadian chains (Tim Hortons, Harvey's, Swiss Chalet, St-Hubert, Pizza Pizza). Edamam doesn't mention Canada. Cronometer (Revelstoke, BC) has no public API.

Bottom line: free Canadian *restaurant menus* don't exist anywhere. Only Nutritionix and FatSecret Premier (both paid, both server-only) carry them.

## How it would fit Forge

**Search.** Your own library first, as now. Then a "Health Canada" section from the bundled CNF, searched in memory (word order and accents ignored, English and French). Then a "Search Open Food Facts" row that runs on submit. Every result shows where it came from.

**Picking a food.** A `Food` holds one serving size, so the importer asks which one: 100 g, or one of the food's own measures. Weight measures become g, volume measures become ml, and "1 large egg" / "1 breast" / "1 slice" become 1 piece with the measure kept in the name. Macros are the per-100 g value × grams ÷ 100. CNF's own calorie figure is kept, never recomputed from 4/4/9.

**The Canadian cup.** CNF measures and Canadian labels use a 250 ml cup; Forge's `cup` is the US 236.588 ml. So Canadian volumes are saved as ml, never as `cup`. USDA's household cups are US cups, so those could map to `cup`.

**Saved copies.** The picked food is copied into the library like a hand-made one, so meals keep working offline and Edit Entry behaves as today. An optional source field (CNF code or OFF barcode) on `Food` and `MealFood` lets the library and meal editor show where a food came from. Existing data decodes it as empty, so nothing breaks.

**Open Food Facts specifics.**

- Use `search.openfoodfacts.org` for text search (0.4–0.7 s measured) and `world.openfoodfacts.org/api/v3/product/<barcode>` for single products. The `ca.openfoodfacts.org` search is now login-only ("heavy abuse by LLMs and scrapers"), and the older search endpoint took 6–34 s.
- Prefer the label values. Flag products that fail a calories-vs-macros check or carry OFF's own data-quality warnings, visibly, rather than hiding or fixing them.
- Offline, rate-limited (429), overloaded (503) and other server errors each get a visible state. Nothing fake is ever shown.

**Credits.** A Sources screen in Settings cites:

- "Canadian Nutrient File, Health Canada, 2026. Contains information licensed under the Open Government Licence – Canada", with a link to the licence.
- Open Food Facts under the ODbL, with a link. OFF also wants the notice on the search screen itself.
- The Mifflin–St Jeor formula. A researcher reported that App Review has rejected a meal-plan app for missing health citations.

No Government of Canada logos, and no wording that implies Health Canada endorses Forge.

## Obligations and risks

- **CNF terms** "ask that" nutrient values not be modified (expressing them in other serving sizes is explicitly fine). Whether a user editing a saved CNF food counts is unsettled. Relabelling an edited food "edited, based on CNF" sidesteps it; Health Canada's contact is cnf.users@hc-sc.gc.ca.
- **ODbL (Open Food Facts):** attribution with a link is required. Share-alike applies to a *database* you distribute. A per-user saved copy on one phone is very likely not that, but OFF hasn't confirmed it (their contact: reuse@openfoodfacts.org). It *would* apply if Forge later shared or synced food libraries through the server, or bundled an OFF extract.
- **Privacy:** CNF sends nothing. OFF receives the search text and the phone's IP address, and keeps logs for 3 years (no profiling, no selling). The safe App Store label is "Search History — Not Linked to You — App Functionality", and the search screen should say searches go to Open Food Facts. OFF also asks apps for a User-Agent carrying a contact address (the developer's, never the user's).
- **Reliability:** OFF is volunteer-run, with no published uptime guarantee and occasional 500/503 errors. Hence a separate, labelled, submit-only search with loud failures. CNF has no runtime dependency at all.
- **Freshness:** bundled CNF only changes with an app release. That's fine, since Health Canada took 11 years between editions.
- **USDA's future** is murky: the research agency that runs FoodData Central is under a contested reorganisation, with a court stay that ran to 2026-12-11. That's another reason to bundle rather than call it live.

## Decisions for Ryan

1. **The plan:** CNF bundled, then Open Food Facts live? Or stay fully offline for now (CNF only)?
2. **One serving per food, or several?** Today a food has one serving, and amounts can't cross weight / volume / count. So a CNF egg saved as "1 piece" can never be entered in grams. Keep that, so the importer just asks which serving? Or let a database food carry its gram weights, so one pick works in g *and* pieces? That bends the "never across dimensions" rule for those foods. Recommendation: keep one serving for v1.
3. **Names:** show CNF's formal names ("Chicken, broiler, breast, meat, roasted") as they are, or tidy them for display? Show the device language's name, falling back to the other?
4. **Barcode scanning:** in scope later? Open Food Facts handles barcodes keylessly. It would need the camera (VisionKit, a system framework) and a camera-permission prompt.
5. **USDA as a third source:** worth adding the ~3,345 foods CNF lacks (mostly US beef cuts, baby food, game, US cereals; English only)? Recommendation: only if CNF misses come up in use.
6. **Paid data later:** if Forge goes public and the server gets a stable home, ask FatSecret for a Premier quote for Canada + French (the only paid source with curated Canadian brands and chains)? Any monthly budget ceiling?
7. **Branch:** build on `meal-plans`, or wait for its merge into `dev` and start a new branch?

## Ryan's decisions (2026-12-13) and what was built

1. **Stay fully offline.** Health Canada's Canadian Nutrient File 2026 is bundled; Open Food Facts is not used for now.
2. **Keep gram weights so database foods work in both.** A food from Health Canada carries grams per piece and per ml, so it can be measured in g, oz, ml, cup, tbsp, tsp or pieces, in Choose Amount and on the meal's food card. Foods made in New Entry are unchanged (no weights, units within one dimension). **Cups stay US** (236.588 ml; tbsp and tsp unchanged too). Ryan first asked for Canadian 250 ml cups, then kept the US size. Health Canada's measures are in ml, so its "250 ml" shows as a little over a cup; database foods convert through ml, so nothing else is needed.
3. **Barcode scanning: yes, against a bundled Open Food Facts Canada extract** (Ryan, 2026-12-13: offline, not live). Built the same day: Add Food's Scan Barcode reads the barcode with VisionKit's live scanner (or it's typed), looks it up in the saved foods, then in a copy of Open Food Facts' 128,744 products sold in Canada (export of 2026-12-12, 9.6 MB of text, about 3 MB compressed) kept in the app. A product goes to Choose Amount with the label's serving ("4 slices (50 g)"), its piece or cup weight where the label gives one, and any data problem shown as "Check these numbers against the label", never fixed. A product that isn't listed, or is listed without calories and macros, goes to New Entry with the barcode kept, so the next scan finds the food made there. ODbL: the notice is on Scan Barcode and Choose Amount, and Settings → Sources links Open Food Facts and the licence and shares the bundled file itself. Rebuilding the extract: `tools/barcodes/README.md`. **Same day, after his first scans found nothing** (3 scans, including a President's Choice granola; 16 PC granolas are in the list, so likely that product isn't): Ryan asked for USDA FoodData Central's branded foods as a second bundled list (442,141 US products, release of 2026-10-29, public domain) and for Open Food Facts online as the last step, only when neither list has the product, with nothing on screen saying where it looks. Both lists now ship block-compressed (15.5 MB together). Online uses API v3 (v2 hung over 40 s on missing barcodes); only the barcode leaves the phone.
4. **Branch:** `food-database`, off `meal-plans`, so `meal-plans` can still merge into `dev` on its own once signed off.

Calls made without Ryan (open to change): names are shown as Health Canada writes them ("Chicken, broiler, breast, meat, roasted"), English on screen and French searchable; food names may be up to 150 characters (Health Canada's run to 142; plan names stay at 50) and the food card shows two lines; a picked food is saved per 100 g with Health Canada's unrounded values; the first piece offered is Health Canada's first listed size unless that is an extreme one ("extra small" banana), then a medium one; Settings → About → Sources credits the licence and also cites the Mifflin–St Jeor paper behind the calorie targets. How it works in code: CLAUDE.md → Meal Plans → "Health Canada's foods"; rebuilding the bundled data: `tools/cnf/README.md`.

## Sources (main)

- CNF 2026 dataset: https://open.canada.ca/data/en/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109
- CNF about page ("interim measure"): https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/nutrient-data/canadian-nutrient-file-about-us.html
- Open Government Licence – Canada: https://open.canada.ca/en/open-government-licence-canada
- Open Food Facts API (rate limits, User-Agent): https://openfoodfacts.github.io/openfoodfacts-server/api/
- Open Food Facts terms and data reuse: https://world.openfoodfacts.org/terms-of-use and https://world.openfoodfacts.org/data
- Search-a-licious: https://search.openfoodfacts.org/
- USDA FoodData Central API guide: https://fdc.nal.usda.gov/api-guide/ and downloads: https://fdc.nal.usda.gov/download-datasets/
- FatSecret editions and localisation: https://platform.fatsecret.com/api-editions and https://platform.fatsecret.com/docs/guides/localization
- Nutritionix pricing: https://www.nutritionix.com/api
- Edamam plans: https://developer.edamam.com/food-database-api
- UofT FLIP: https://labbelab.utoronto.ca/projects/food-label-information-price-flip/
- Apple App Privacy definitions: https://developer.apple.com/app-store/app-privacy-details/

The full research output (all 37 candidates with their source lists, probe results and the fact-check verdicts) is kept device-locally at `Claude/working-memory/food-db-research-raw.json` (gitignored).
