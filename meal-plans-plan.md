# Meal Plans — dev plan

**Status (2026-12-13):** built on `meal-plans` (phases 1–6 done, phase 7 QA done in simulators: iPhone 17 Pro, SE 3rd gen, iPhone Duo closed / open wide / open tall). 201 unit tests pass; Debug builds warning-free with Xcode 27.2 and 27.3 beta, including a signed device build. Waiting on Ryan's check on his Duo, then merge into `dev`. Departures from this plan found during QA are in CLAUDE.md → Meal Plans (step 1 uses stepper readouts, not wheels; the removed-slot guard; the closed-Duo sheet inset).

**Design canvas:** https://claude.ai/artifact/9h6RBfQyWVrFnCJ82g5uxe (pages: iPhone, iPhone Duo, Parts). The Set Meal Targets, Meal and Add Food screens are working prototypes: their steppers, locks, tabs and deletes respond in Play.

**Branch:** `meal-plans`, cut from `dev`. Leave the unstaged `SessionClient.swift` hostname change and the `ForgeWatch.xcscheme` change out of every commit.

## What it is

A fourth item in the History menu, **Meal Plans**, beside Body Weight, Progress Photos and Settings. It plans what goes in each meal against daily calorie and macro targets worked out from weight, height, a weekly weight goal and a protein goal. Nothing is logged: no diary, no times, no history of what was eaten.

Screens: Meal Plans (home) → Set Meal Targets → Meal (editor, full-screen cover) → Add Food (sheet: History search / New Entry / Edit Entry).

## Decisions (assumptions made without asking, and fixes to the drawing)

1. **One plan for the day.** The home lists one meal per slot, Meal 1 to Meal N, N being the meal count from step 1. Each slot holds one named meal. Multiple alternative meals per slot (or several day plans) is a later feature.
2. **Formula.** Mifflin–St Jeor for a man, age fixed at 30, activity factor 1.55 (lifting 3–5 days a week). Maintenance ± 500 cal a day per lb a week (≈3,500 cal per lb). Floor of 1,500 cal. Protein = g/lb × body weight. Fat = 25% of calories, never under 0.3 g/lb. Carbs = what's left ÷ 4. Calories round to 10. Age and activity live as named constants in one place so they can get inputs later.
3. **Units** follow `settings.weightUnit`: weight wheel and weekly rate in kg, protein per kg, height in cm when the unit is kg. Mockups show lb.
4. **Weight and height start from Body Weight**: the latest `BodyWeightEntry` and `settings.heightCm`, else 170 lb / 5′9″. Changing them in Set Meal Targets does not write back to Body Weight.
5. **Set Meal Targets saves as you go.** It has Back only, no Save, as drawn. The step badges ①②③ jump to their step.
6. **Meal targets split evenly**, each column on its own (more protein for a meal does not change its calories). Rounding remainders go to the earliest meals (96, 96, 96, 95 g). Calories move in 5 cal notches, grams in 1 g. *Amended 2026-12-13 (Ryan): a meal's calories and macros now move together, so more protein for a meal does add its calories; see decision 7.*
7. **Auto-adjust.** Changing a meal by one notch moves one unlocked other meal the opposite way: on + the unlocked meal with the most of that column gives a notch; on − the one with the least takes it. Repeated taps spread the change across the others. A locked meal never moves on its own but can still be edited by hand. Editing a meal does not lock it. *Amended 2026-12-13 (Ryan: cutting a meal's calories while its macros stayed put "doesn't make sense"; a 100 cal meal could keep 45 g of protein):* the rest of the meal moves with the notch. A calorie notch carries protein, carbs and fat in the mix of the meal it comes from (a raise takes a slice of the meal that gives it, a cut gives away a slice of this one), so cutting a meal to a third cuts each of its macros to a third. A gram of protein or carbs carries 4 cal, a gram of fat 9, so a macro notch moves the meal's calories too (calories can then leave the 5s). The meal that makes up the difference moves by the same amounts in every column, so each column still adds up and every meal's protein, carbs and fat keep coming to about its calories. Targets are stored unrounded (a 5 cal slice is a fraction of a gram, and rounding every notch left small macros stuck while large ones drifted) and shown rounded by largest remainder, so the shown meals always add up to the daily targets.
8. **When the daily targets change** (steps 1–3), locked meals keep their values and the unlocked ones share what is left evenly.
9. **"Meals don't add up".** When the meals' sum differs from the daily targets in any column, a row of differences appears under Daily Targets (zero green, otherwise the theme colour) with a warning line, and Back shows an alert: "Daily targets not met — Your meals add up to 25 cal less and 50 g more protein than your daily targets." Buttons: Leave Anyway / Keep Editing (bold, default).
10. **Lowering the meal count** drops the highest slots. If one of those slots holds a planned meal, confirm first ("Meal 4, Pre-bed Shake, will be removed").
11. **On target** = within 5% of the target, and at least ±20 cal / ±2 g. On target is green `#6BE38F` with a check when the gap is zero, else the signed gap in green; off target uses `settings.fgColor`. If the theme is green, on target uses white so the two states never share a colour. The check glyph and signed numbers mean colour is never the only signal.
12. **Food cards (fix to the drawing).** The drawn card had five rows per macro with no stated meaning for two of them. Built as four: grey = the food's amount per serving; gap = the meal's remaining gap for that macro (same as the header, repeated so the stepper to push is obvious); chip = meal status; stepper = how much of that macro this food contributes. The drawn accent row above the stepper is dropped. *Superseded 2026-12-13 by decision 20.*
13. **Food card steppers set the portion by macro.** + on PROT raises this food's protein by 1 g (CAL by 10) by scaling its amount; the other three follow. A macro the food has none of gets a dimmed, inert stepper. Amounts are stored unrounded and shown rounded for their unit (decision 19). Five taps on rice's CARB stepper close the example meal's −6 g gap. *Superseded 2026-12-13 by decision 20: a card is set by its serving.*
14. **A saved food** holds a name, a serving size (amount + unit) and the calories, protein, carbs and fat in that serving. A meal stores a copy of each food (with `foodId` back to the library) plus the amount and unit going into the meal. Edit Entry updates the library entry and every meal food carrying that `foodId` (their amounts stay; their macros follow). Deleting a library food (swipe in History) leaves meals untouched.
15. **Add Food sheet.** Gets a Close X top-left like `ExerciseOptionsSheet` (the closed Duo has no swipe affordance). The drawn History-tab "Add" at the bottom is dropped: each result has its own Add, which opens a Choose Amount stage; after Add to Meal the sheet returns to History and the result reads "✓ Added", so several foods can go in without reopening the sheet. New Entry's button is Save & Choose Amount: it saves to the library, then opens Choose Amount. Edit Entry: Back and Save both return to History, as drawn. Detents: History and New/Edit large, Choose Amount medium, animated under one `withAnimation` like `ExerciseOptionsSheet`.
16. **Empty states** (none were drawn): Meal Plans before targets ("Set your targets first" + Set Meal Targets button); slots with nothing planned (dashed card with the slot's target and a plus); a meal with no food ("No food yet"); History with no saved foods ("No saved foods yet" + New Entry); a search with no match ("No saved food matches “quinoa”" + Create “Quinoa”, which opens New Entry with the name filled in).
17. **Meal editor bar** keeps the drawn footer: Add Food, then Cancel / Save / Edit. Edit switches the cards to compact rows with delete and drag-to-reorder (the `ReorderDeleteView` pattern), and the button reads Done. The pencil beside Meal Targets opens Set Meal Targets. A "MEAL 2 OF 4" caption above the name ties the meal to its slot. *Amended 2026-12-13: the caption is folded into the targets heading ("Meal 2 Targets") so the fixed header spends one line less.*
19. **Serving sizes (added after approval).** Units: g, oz, ml, cup, tbsp, tsp, piece. New/Edit Entry has a Serving size row (amount with −/+, unit picker; default 100 g) and the macro wheels read "Calories and macros in 100 g". Choose Amount shows the food, its saved serving, an amount wheel with −/+, a unit picker limited to units it can convert to (mass: g, oz; volume: ml, cup, tbsp, tsp; count: piece), live macro tiles for that amount, and Add to Meal. Conversions: 1 oz = 28.3495 g; 1 cup = 236.588 ml, 1 tbsp = 14.7868 ml, 1 tsp = 4.92892 ml. *Amended 2026-12-13: database foods also convert across weight, volume and pieces through their gram weights (see `food-database-research.md`). Ryan briefly asked for Canadian 250 ml cups, then kept these US sizes.* Wheel steps: g and ml 5, oz 0.5, cup 0.25, tbsp 0.5, tsp 0.5, piece 0.5. Display: g and ml whole numbers, others up to two decimals ("0.5 cups", "1 tbsp"). On a meal, each food card shows its amount as a button (tap → Choose Amount for that food, titled Change Amount) and labels the grey row "per 100 g". Meal Plans' meal summary lists foods by amount ("125 g", "2 cups"). *Amended 2026-12-13: on a meal, the amount button and Change Amount gave way to the card's serving wheel (decision 20).*
18. **Titles:** Set Meal Targets keeps the grey title as drawn; Meal Plans, Add Food and Edit Entry use the theme colour.
20. **Meal editor rework (Ryan's mockup, 2026-12-13; his to suggest, mine to finish).** Header fixed, food cards scroll, footer as before. Header: name; "Meal N Targets" + pencil; each target over its status chip; Meal Total card with the gap per macro (Ryan's check when exactly met, else the signed gap over "under"/"over") and the total in white; a row of Ryan's chevrons pointing up from the cards. Food card: name + pencil; status chips with the food's share of each macro under them in the meal's status colour; SERVING with an amount wheel and a white + / − stepper beside it. Gone: per-macro steppers, grey per-serving values, the amount button and Change Amount. Not drawn, so mine: the unit is a small menu under SERVING (only when the unit converts; switching snaps to the new unit's notch, 1 cup → 235 ml); the stepper is white because on this screen the theme colour means off target; columns in the header, the Meal Total card and the cards are inset alike so they line up.

## Data model (new files in `Forge/Data Model/` — a traditional group, so each needs pbxproj surgery)

- `Macros.swift` — `struct Macros: Codable, Equatable { calories, protein, carbs, fat: Double }` with `+`, `*` (scale), `subscript(MacroKind)`, `static let zero`. `enum MacroKind: Int, CaseIterable { calories, protein, carbs, fat }` with `chipLabel` (CAL/PROT/CARB/FAT), `title`, `notch` (5 or 1 for targets; 10 or 1 for food steppers), `unitSuffix`.
- `MealTargets.swift` — `struct MealTargetsSettings: Codable { mealCount: Int; weightLbs: Double; heightCm: Double; goal: WeightGoal; ratePerWeekLbs: Double; proteinPerLb: Double; meals: [MealTarget] }`, `enum WeightGoal: String, Codable { lose, maintain, gain }`, `struct MealTarget: Codable, Equatable { var macros: Macros; var locked: Bool }`. Ranges as static constants: meals 1–15, weight 50–500 lb, height 4′0″–8′0″, rate 0.25–2.0 lb/week in 0.25 steps, protein 0.5–2.0 g/lb in 0.1 steps.
- `MealPlan.swift` — `enum ServingUnit: String, Codable, CaseIterable { g, oz, ml, cup, tbsp, tsp, piece }` (dimension, factor to base, wheel step, display), `struct ServingSize: Codable, Equatable { amount: Double; unit: ServingUnit }`, `struct Food: Identifiable, Codable { id; name; serving: ServingSize; perServing: Macros }`, `struct MealFood: Identifiable, Codable { id; foodId: UUID; name; serving: ServingSize; perServing: Macros; amount: ServingSize }` with `multiplier` (amount converted to the serving's unit ÷ serving amount) and `macros`, `struct Meal: Identifiable, Codable { id; name: String; foods: [MealFood] }`. The day plan is `[Meal?]` indexed by slot.
- UserDefaults keys: `"mealTargets"`, `"mealPlan"`, `"foodLibrary"`. Every new field optional or defaulted so later additions decode old data.

## Logic (pure, no SwiftUI) — `Forge/View Model/MealTargetsCalculator.swift`

`enum MealTargetsCalculator` with static functions, ported from the prototype's `Targets.dc.html` script, which already produces the mockup's numbers:

- `dailyTargets(for:) -> (macros: Macros, maintenance: Double, adjustment: Double, floored: Bool)`
- `evenSplit(_ total: Double, into n: Int, notch: Double) -> [Double]`
- `resplit(daily: Macros, meals: [MealTarget]) -> [MealTarget]` (locked keep, unlocked share the rest)
- `adjust(meals:index:kind:direction:) -> [MealTarget]` (one notch, absorbed per decision 7)
- `mismatch(daily:meals:) -> Macros` (sum − daily per column; all zero = balanced)
- `status(total:target:kind:) -> (gap: Int, onTarget: Bool)` (decision 11)
- `servings(toReach value: Double, perServing: Double) -> Double` for the food steppers

## View model — `Forge/View Model/MealPlanViewModel.swift`

`final class MealPlanViewModel: ObservableObject` with `@Published targets: MealTargetsSettings?`, `@Published meals: [Meal?]`, `@Published library: [Food]`; `init(userDefaults: UserDefaults = .standard)` for test isolation (same pattern as `BodyWeightViewModel`). Saves through Combine sinks, never `didSet` on `@Published` (CLAUDE.md gotcha). Injected once in `ForgeApp.body` with `.environmentObject(MealPlanViewModel())` beside the other view models. Methods: `setTargets…` (each step, re-splitting), `adjustMealTarget`, `toggleLock`, `setMealCount` (returns the slots that would lose food, for the confirm), `saveMeal`, `addFood(_:toMealAt:)`, `createFood`, `updateFood` (propagates by `foodId`), `deleteFood`, `searchLibrary(_:)` (case-insensitive contains, most recently used first).

## Views — `Forge/Views/Meals/` (synchronized group, files auto-link)

- `MealPlansView` — home. Empty state without targets; Daily Targets card with a "Planned so far" row; meal slot cards (filled: name, status, four value chips; empty: dashed, target, plus). Toolbar: Back, Set Meal Targets (`slider.horizontal.3`).
- `SetMealTargetsView` — fixed header (back, title, ①②③ jump badges) over a scroll of steps 1–3, Daily Targets, Meal Targets. Leave alert via `.navigationBarBackButtonHidden` + a custom back that checks the mismatch.
- `MealEditorView` — full-screen cover wrapped in its own `NavigationStack` (Duo rule). Fixed header (slot caption, name `TextField`, Meal Targets row, gaps, chips, Meal Total, chevrons), scrolling food cards, fixed footer. Cancel discards a draft copy; Save commits.
- `FoodCardView` — the card from decision 12/13.
- `AddFoodSheet` — one sheet morphing between History / New Entry / Edit Entry stages and detents.
- `MacroWheel` — wheel picker + split −/+ capsule, matching `HomogeneousSetPicker`'s wheel and button styling (same haptics). Used by step 1, meal targets and food entries.
- `MacroIcon` — the four icons from `/Users/ryandiv/Temp/Icons` added to `Assets.xcassets` as template-rendered vector image sets (`MacroCalories`, `MacroProtein`, `MacroCarbs`, `MacroFat`, Preserve Vector Data on). The butter SVG has wide padding in its viewBox: crop it so the four sit at the same visual size.
- History menu: in `CompletedWorkoutsView`, add `Label("Meal Plans", systemImage: "fork.knife")` after Progress Photos (before the divider) and a `.navigationDestination(isPresented:)` to `MealPlansView`.

All new list rows (meal slot cards, search results, edit rows) follow the instant-in / fade-out pressed highlight where iOS gives them one; padding equal on all four sides on every padded element (chips, cards, buttons).

## iPhone Duo (per CLAUDE.md "iPhone Duo")

- Read `@Environment(\.forgeBarsAreVertical)` in each view that declares `.toolbar`; when vertical, bar items become plain `Label`s with `.tint(settings.fgColor)`: Meal Plans (Back; Set Meal Targets; prominent Edit Meal when a meal is selected beside the list), Set Meal Targets (Back), Meal (Cancel, prominent Save at the top; Add Food, Edit at the bottom). The iPhone footer and header buttons hide in that case.
- Regular width, wide: Set Meal Targets puts steps 1–3 in a 400 pt pane on the left and Daily + Meal Targets on the right (Ryan's suggestion). Meal Plans puts the day and slot list on the left and the selected meal's summary on the right. Meal puts the fixed header in a 360 pt pane on the left and the food cards on the right. Width-driven `HStack`s with one flexible column (layout-loop trap).
- Regular width, tall (horizontal bars): Set Meal Targets single scroll with steps 2 and 3 side by side and meal targets in two columns; Meal with food cards in two columns; system toolbar top (Cancel, Save) and bottom (Add Food, Edit).
- Add Food: closed, the sheet spans the side column (`.forgeSheetSpansSideColumn()`); open, a centred bottom sheet with search results in two columns.
- Measure with `onGeometryChange` / `readingWidth(into:)`, never `UIScreen.main`. Folds: no special layout in this release (the two-pane wide layouts already sit either side of a book fold if `readingFold` is wired the way Home does it; do that only if it costs nothing extra).

## Phases

Each phase ends with a warning-free build and the full test suite passing (`xcodebuild test -project Forge.xcodeproj -scheme Forge -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`).

### Phase 1 — Model and maths (test first)

Add `Macros`, `MealTargets`, `MealPlan`, `MealTargetsCalculator` (pbxproj surgery for both groups). New suite `MealTargetsCalculatorTests` (Swift Testing), each case written before the code:

- 150 lb, 68 in, gain 1 lb/week, 1.2 g/lb → 3,000 cal / 180 g / 383 g / 83 g; maintenance 2,500.
- Same body, lose 1 lb/week → 2,000 / 180 / 194 / 56.
- Floor: a small body losing 2 lb/week clamps to 1,500 and reports `floored`.
- Fat floor: when 25% of calories is under 0.3 g/lb, fat = 0.3 g/lb.
- Even split of 3,000 / 180 / 383 / 83 into 4 → 750 / 45 / 96,96,96,95 / 21,21,21,20; sums equal the daily targets.
- Resplit keeps locked meals and splits the rest; all locked → unchanged.
- Adjust: + on Meal 2 calories takes 5 from the largest unlocked other meal; with Meals 1–3 locked, editing Meal 4 by −25 cal / +50 g protein leaves a mismatch of −25 / +50 / 0 / 0.
- Meal count 4 → 3 → 4 re-splits and keeps locks of surviving meals.
- Status tolerance at the boundaries (5% vs the ±20 cal / ±2 g minimums).
- Amount to reach a macro value; zero-per-serving macros are inert.
- Unit conversion: 150 g ↔ 5.29 oz; 2 tbsp ↔ 6 tsp ↔ 0.125 cup; mass ↔ volume refused; a meal food's macros at 150 g of a 100 g serving are 1.5×.

New suite `MealPlanViewModelTests` (isolated `UserDefaults` suites, `final class` init/deinit): persistence round-trip of targets, plan and library; old JSON without optional fields still decodes; `updateFood` propagates by `foodId` and leaves other meals alone; `deleteFood` leaves meals intact; `setMealCount` reports slots that would lose food.

### Phase 2 — Entry point and home

`MealPlanViewModel` injected in `ForgeApp`; History menu item; `MealPlansView` with the no-targets empty state, empty slots and planned slots; macro icon assets. Mock data for previews and `-ForgeQA` in `MockData.swift` (a planned day matching the canvas: Oats & Whey, Chicken & Rice, Salmon & Potatoes, empty Meal 4).

### Phase 3 — Set Meal Targets

`MacroWheel`; steps 1–3 with ranges and units; Daily Targets with the maintenance note; Meal Targets with locks and auto-adjust; the mismatch row and the leave alert; pre-fill from Body Weight.

### Phase 4 — Meal editor

Full-screen cover with draft/commit; header with live gaps and Meal Total; `FoodCardView` steppers; edit mode (delete, reorder); empty state; pencil → Set Meal Targets.

### Phase 5 — Add Food

History with search, Add → Added, Edit → Edit Entry; New Entry saving to library and meal; Edit Entry propagating; both empty states; Create “query” prefill; detent morph.

### Phase 6 — iPhone Duo

Vertical bar items for all four screens; wide and tall two-pane / two-column layouts; sheet rules. Check on the "iPhone Duo" simulator (make my own; boots closed) using the hinge UI test for open poses, and on Ryan's Duo with a normal Debug build (never `-ForgeQA` on his data).

### Phase 7 — QA and docs

Simulator pass on iPhone SE (3rd gen), iPhone 17 Pro and 17 Pro Max: long meal and food names, 1 and 15 meals, kg units, the green theme, VoiceOver labels on steppers and chips. Update CLAUDE.md: a Meal Plans section (screens, keys, calculator, the Duo specifics), the test count, and tick the roadmap entry. Ask Ryan before committing or pushing.

## Later, not in this release

Age and activity inputs; a prompt on Meal Plans when a newer weigh-in differs from the targets' weight; several day plans or alternative meals per slot; serving-size units (grams, cups) on foods; sharing a meal plan like `.forgeplan`.
