# Barcode lists: Open Food Facts (Canada) and USDA branded foods, bundled

Meal Plans' Scan Barcode looks a barcode up in this order: the saved foods, then two lists that ship inside the app (Open Food Facts' products sold in Canada, then USDA FoodData Central's US branded foods), then Open Food Facts online, only when neither list has the product with its values (Ryan, 2026-12-13: "most options", no sign on screen of where it is looking). These scripts build the two lists from their publishers' downloads. The app reads them with `BarcodeDatabase.swift`; the online lookup is `OpenFoodFactsLookup.swift`.

| File | Built by | From | Products (2026-12-13) |
|---|---|---|---|
| `Forge/Barcode Lists/off-canada.fbl` | `build_off.py` | Open Food Facts' nightly CSV export, rows tagged `en:canada` | 128,744 (export of 2026-12-12), 3.3 MB |
| `Forge/Barcode Lists/usda-branded.fbl` | `build_usda.py` | FoodData Central's Branded Foods CSV download, US products | 442,141 (release of 2026-10-29), 12.2 MB |

Never edit them by hand; change the scripts and rebuild. `labels.py` holds what the two share: the label rules and the file format.

## The file format

`labels.write_list` writes `FORGEBL1`, the header text (`#` lines carrying the source, the export date, the product count, the licence, and what each column means; then the column names), an index with each block's first barcode, then the product lines: tab-separated, sorted by barcode, in raw-DEFLATE blocks of about 32 KB. The app memory-maps the file and unpacks one block per lookup, so nothing loads up front. Compressed, the two lists take about 15.5 MB instead of 57 MB as text. Every build reads the file back and fails unless each line comes back as written. To see one as text:

```bash
python3 -I tools/barcodes/labels.py dump "Forge/Barcode Lists/off-canada.fbl" > /tmp/off-canada.tsv
```

Columns, both lists: `code` (the barcode zero-padded to 14 digits, so UPC-A, EAN-13 and EAN-8 forms of one GTIN are one key), `name`, `brand`, `per` (the four values are per 100 g, or per 100 ml), `kcal`, `protein`, `carbs`, `fat`, `serving` (the label's serving in that unit), `household` (its household measure), `piece_g` / `piece` (grams in one piece and what it is; an empty name is an unnamed piece), `ml_g` (grams in one ml), `issues`.

## Rebuilding

```bash
# Open Food Facts: about 1.6 GB, regenerated nightly. The export date is its Last-Modified date.
mkdir -p /tmp/off && cd /tmp/off
curl -sSIL https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz | grep -i last-modified
curl -sSL -R -o products.csv.gz https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz

# USDA: about 450 MB zipped, 3 GB unzipped, released twice a year. Pick the newest
# FoodData_Central_branded_food_csv_<date>.zip on https://fdc.nal.usda.gov/download-datasets/
mkdir -p /tmp/usda && cd /tmp/usda
curl -sSL -o branded.zip https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_branded_food_csv_2026-10-29.zip
unzip -q branded.zip -d x

cd <repo root>
python3 -I tools/barcodes/build_off.py /tmp/off/products.csv.gz --export-date YYYY-MM-DD
python3 -I tools/barcodes/build_usda.py /tmp/usda/x/FoodData_Central_branded_food_csv_2026-10-29 --release 2026-10-29
```

About 90 seconds and 30 seconds. Each checks the label rules first (`labels.self_test`), then stops with an error rather than writing a partial file (too few rows or products, a tab or line break left in a field, a file that doesn't read back). Then run `BarcodeTests`: it checks the counts and dates, reads every line of both lists, and looks up known products; update its expected counts.

## What the scripts decide

- **Which products:** Open Food Facts rows tagged `en:canada`; USDA rows sold in the US, the newest record of each barcode (USDA keeps every version of a product). A code of 8 to 14 digits, and a name or all four values. A product listed without values is kept, so a scan can say "listed, but not its calories" instead of "not found".
- **Values:** Open Food Facts' `carbohydrates-total` when given (Canadian labels give total carbohydrate), else `carbohydrates`; calories from `energy-kcal`, else kJ ÷ 4.184. USDA's nutrients 1008 (energy; else 2048, 2047, or kJ 1062 ÷ 4.184), 1003 protein, 1005 carbohydrate, 1004 fat, per 100 g or per 100 ml.
- **Serving:** Open Food Facts: the bracketed metric amount of a label ("2 slices (79 g)" → 79 g), or a plain "30 g"; none when its own parsed `serving_quantity` disagrees. USDA: `serving_size` in g or ml, household text up to any bracket or "|". The values' unit is the serving's; without a serving, ml when the package is sold by volume.
- **Pieces and cups:** for a serving in grams, a count measure gives grams per piece ("2 slices" of 79 g → 39.5 g a slice; "ea", "pcs", "PIECES" give an unnamed piece), and a volume measure gives grams per ml ("1/4 cup dry" counts). A label's cup is 250 mL in Canada and 240 mL in the US; tbsp 15 mL and tsp 5 mL in both. Shares of the product ("portion"), weights ("1 ONZ", "50 GRM") and sizes ("2.5 cm cube") give nothing.
- **Names:** USDA's all-caps descriptions and brands go to title case ("KELLOGG'S FROSTED FLAKES" → "Kellogg's Frosted Flakes"); anything with a lower-case letter is left as written. The app puts the brand first when the name lacks it, and calls a product with neither "Unnamed product <barcode>".
- **Issues:** `range` (an impossible value), `energy` (the calories don't match 4/4/9 from the macros, within 20% or 20 kcal), plus Open Food Facts' own checks that concern these values (`energy`, `serving`, `carbs`, `fat`). The app shows them on Choose Amount; it never changes a value.

`OpenFoodFactsLookup.swift` (`LabelRules`) ports these rules for products found online; `OpenFoodFactsLookupTests` checks the port against the same cases as `labels.self_test`. Change one, change both.

## Online

`https://world.openfoodfacts.org/api/v3/product/<barcode>`, keyless, only the barcode and "Forge/<version> (iPhone)" leave the phone. Use v3: on 2026-12-13 v2 hung for over 40 seconds on a barcode Open Food Facts doesn't have, where v3 answers 404 at once; v3.6 returns empty `nutriments`. Open Food Facts asks apps to give a contact address in the User-Agent; none is sent yet.

## Licences

- **Open Food Facts:** the Open Database License (ODbL) 1.0, contents under the Database Contents License. The bundled extract is a derivative database, so it is shared under the ODbL too: its header says so, Scan Barcode and Choose Amount show the notice ("Contains information from Open Food Facts, available under the Open Database License (ODbL)"), and Settings → Sources links Open Food Facts and the licence and offers the list itself as text (Share the Product List). Never put Health Canada's or USDA's data in that file, and never send their values back to Open Food Facts.
- **USDA FoodData Central:** public domain (CC0 1.0). USDA asks to be cited: "U.S. Department of Agriculture, Agricultural Research Service. FoodData Central", in the file's header and in Sources.
