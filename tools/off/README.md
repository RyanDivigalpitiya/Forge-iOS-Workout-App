# Open Food Facts' Canadian products, bundled

Meal Plans' Scan Barcode looks a package's barcode up in a copy of Open Food Facts' products sold in Canada that ships inside the app, so a scan works offline and nothing leaves the phone (Ryan, 2026-12-13). `build_off_bundle.py` makes that copy from Open Food Facts' nightly export: each product's barcode, name and first brand; calories, protein, carbohydrate and fat per 100 g (or per 100 ml); the label's serving in grams or millilitres with its household measure ("2 slices", "1 cup"); the weight of one piece or one millilitre that follows from it; and any data problem, flagged rather than fixed.

Output: `Forge/Assets.xcassets/OpenFoodFactsCanada.dataset/off-canada.tsv`, sorted by barcode, one product per line, with a header that carries the licence notice and what each column means. The app reads it with `BarcodeDatabase` (binary search on the barcode). Never edit it by hand; change the script and rebuild.

## Rebuilding

The export is `en.openfoodfacts.org.products.csv.gz` (about 1.6 GB, regenerated nightly). Use its Last-Modified date as the export date.

```bash
mkdir -p /tmp/off && cd /tmp/off
curl -sSIL https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz | grep -i last-modified
curl -sSL -R -o products.csv.gz https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz
cd <repo root>
python3 -I tools/off/build_off_bundle.py /tmp/off/products.csv.gz --export-date YYYY-MM-DD
```

It takes about 90 seconds. It checks its own parsing rules first, then stops with an error rather than writing a partial file (fewer than a million rows read, fewer than 100,000 Canadian products, a tab or line break left in a field). Then run `BarcodeTests`: it checks the export date, a few known products, and that every line can be found.

The 2026-12-12 export gave 128,744 products: 114,046 with all four values, 60,451 with a label serving, 6,169 flagged.

## What the script decides

- **Which products:** `countries_tags` includes `en:canada`, the code is 8 to 14 digits, and the product has a name or all four values. A product listed without values is kept, so a scan can say "Open Food Facts lists it, but not its calories" instead of "not found".
- **Barcode:** zero-padded to 14 digits, so UPC-A, EAN-13 and EAN-8 forms of one GTIN are one key.
- **Carbs:** `carbohydrates-total` when given (Canadian labels give total carbohydrate), else `carbohydrates`. Calories: `energy-kcal`, else kJ ÷ 4.184.
- **Serving:** the bracketed metric amount of a Canadian label ("2 slices (79 g)" → 79 g, "1 cup (250 mL)" → 250 ml), or a plain "30 g". None when Open Food Facts' own parsed `serving_quantity` disagrees (the label text is ambiguous then). The values' unit (per 100 g or per 100 ml) is the serving's; without a serving, ml when the package is sold by volume, else g.
- **Pieces and cups:** for a serving in grams, a count measure gives grams per piece ("2 slices (79 g)" → 39.5 g per slice; "ea", "pcs" and the like give an unnamed piece), and a volume measure gives grams per ml, with Canadian label sizes: cup 250 ml, tbsp 15 ml, tsp 5 ml. Words for a share of the product ("portion", "serving") and sizes like "2.5 cm cube" give nothing.
- **Issues:** `range` (an impossible value), `energy` (the calories don't match 4/4/9 from the macros, within 20% or 20 kcal), plus Open Food Facts' own data-quality checks that concern these values: calories (`energy`), the serving size (`serving`), carb and fat breakdowns (`carbs`, `fat`). Checks about salt, vegan labels or categories are dropped. The app shows the issues on Choose Amount; it never changes a value.

## Licence

The export is under the Open Database License (ODbL) 1.0, its contents under the Database Contents License. The extract is a derivative database, so it is shared under the ODbL too: its header says so, Choose Amount and Scan Barcode show the notice ("Contains information from Open Food Facts, available under the Open Database License (ODbL)"), and Settings → Sources links Open Food Facts and the licence and offers the file itself (Share the Product List). Never put Health Canada's data in the same file, and never send values from Health Canada or USDA back to Open Food Facts.
