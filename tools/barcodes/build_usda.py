#!/usr/bin/env python3
"""Builds Forge's bundled copy of USDA FoodData Central's branded foods.

Scan Barcode looks a barcode up here when Open Food Facts' Canadian list
doesn't have it, offline. These are US products (the Global Branded Food
Products Database: labels sent in by manufacturers), many of them sold in
Canada under the same barcode. Kept per product, the same columns as
build_off.py: barcode, name, brand, calories and macros per 100 g (or per
100 ml), the label's serving and household measure, the piece or millilitre
weight that follows (a US label's cup is 240 mL), and flagged problems.

Usage (from the repo root; see README.md):

    python3 -I tools/barcodes/build_usda.py /tmp/usda/x/FoodData_Central_branded_food_csv_2026-10-29 \\
        --release 2026-10-29

Writes "Forge/Barcode Lists/usda-branded.fbl", sorted by barcode. Fails loudly
rather than writing a partial file.

Licence: FoodData Central is in the public domain (CC0 1.0). USDA asks to be
cited; the file's header and Settings → Sources do.
"""

import argparse
import csv
import datetime
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import labels  # noqa: E402  (this folder's own module)

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_PATH = os.path.join(REPO, "Forge", "Barcode Lists", "usda-branded.fbl")
MIN_PRODUCTS = 300_000
US = {"United States", "US", ""}
GRAMS = {"g", "grm", "gm"}
MILLILITRES = {"ml", "mlt"}
KCAL, KCAL_SPECIFIC, KCAL_GENERAL, KJ = "1008", "2048", "2047", "1062"
PROTEIN, CARBS, FAT = "1003", "1005", "1004"
NUTRIENTS = {KCAL, KCAL_SPECIFIC, KCAL_GENERAL, KJ, PROTEIN, CARBS, FAT}


def rows(folder, name):
    path = os.path.join(folder, name)
    if not os.path.exists(path):
        labels.fail(f"missing {path}")
    csv.field_size_limit(sys.maxsize)
    with open(path, encoding="utf-8", newline="") as f:
        reader = csv.reader(f)
        header = next(reader)
        yield header
        yield from reader


def column(header, name, file):
    if name not in header:
        labels.fail(f"{file} has no column {name}")
    return header.index(name)


def number(text):
    try:
        value = float(text)
    except ValueError:
        return None
    return value if value == value and abs(value) != float("inf") else None


def household_text(text):
    """'1 Tbsp (15 ml)' → '1 Tbsp'; 'Amount per serving' → ''."""
    text = " ".join(text.split())
    if "(" in text:
        text = text[:text.index("(")].strip()
    return "" if text.lower() in ("amount per serving", "serving", "1 serving") else text


def build(folder):
    # The newest record of each barcode, US products only.
    it = rows(folder, "branded_food.csv")
    h = next(it)
    c_id, c_gtin, c_brand, c_size, c_unit, c_house, c_avail, c_country = (
        column(h, n, "branded_food.csv") for n in
        ("fdc_id", "gtin_upc", "brand_name", "serving_size", "serving_size_unit",
         "household_serving_fulltext", "available_date", "market_country"))
    best = {}
    records = skipped_code = skipped_country = 0
    for r in it:
        records += 1
        if r[c_country] not in US:
            skipped_country += 1
            continue
        code = r[c_gtin].strip()
        if not code.isdigit() or not 8 <= len(code) <= 14 or int(code) == 0:
            skipped_code += 1
            continue
        key = code.zfill(14)
        rank = (r[c_avail], int(r[c_id]))
        if key not in best or rank > best[key][0]:
            best[key] = (rank, r[c_id], r[c_brand], r[c_size], r[c_unit], r[c_house])
    chosen = {v[1]: k for k, v in best.items()}

    it = rows(folder, "food.csv")
    h = next(it)
    f_id, f_desc = column(h, "fdc_id", "food.csv"), column(h, "description", "food.csv")
    names = {}
    for r in it:
        if r[f_id] in chosen:
            names[r[f_id]] = r[f_desc]

    it = rows(folder, "food_nutrient.csv")
    h = next(it)
    n_id, n_nut, n_amount = (column(h, n, "food_nutrient.csv") for n in ("fdc_id", "nutrient_id", "amount"))
    values = {}
    for r in it:
        if r[n_nut] in NUTRIENTS and r[n_id] in chosen:
            value = number(r[n_amount])
            if value is not None:
                values.setdefault(r[n_id], {})[r[n_nut]] = value

    products = {}
    skipped_empty = 0
    for key, (_, fdc_id, brand_name, size, unit, house) in best.items():
        v = values.get(fdc_id, {})
        kcal = next((v[n] for n in (KCAL, KCAL_SPECIFIC, KCAL_GENERAL) if n in v), None)
        if kcal is None and KJ in v:
            kcal = v[KJ] / 4.184
        protein, carbs, fat = v.get(PROTEIN), v.get(CARBS), v.get(FAT)
        name = labels.clean(labels.title_case(names.get(fdc_id, "")), labels.MAX_NAME)
        complete = None not in (kcal, protein, carbs, fat)
        if not name and not complete:
            skipped_empty += 1
            continue
        brand = labels.clean(labels.title_case(brand_name), labels.MAX_BRAND)
        per = "ml" if unit.strip().lower() in MILLILITRES else "g"
        amount = number(size) if unit.strip().lower() in GRAMS | MILLILITRES else None
        if amount is not None and not 0.5 <= amount <= labels.MAX_SERVING:
            amount = None
        household = household_text(house) if amount is not None else ""
        piece_g = piece = ml_g = None
        if amount is not None:
            piece_g, piece, ml_g = labels.household_weights(household, amount, per, cup_ml=labels.US_CUP_ML)
        issues = labels.issues_for(kcal, protein, carbs, fat, "")
        products[key] = [key, name, brand, per,
                         labels.fmt(kcal, 1), labels.fmt(protein, 2), labels.fmt(carbs, 2), labels.fmt(fat, 2),
                         labels.fmt(amount, 2), labels.clean(household, 40),
                         labels.fmt(piece_g, 2), labels.clean(piece or "", 30), labels.fmt(ml_g, 4),
                         ";".join(issues)]

    if records < 1_000_000:
        labels.fail(f"only {records} branded records read: is this the full download?")
    if len(products) < MIN_PRODUCTS:
        labels.fail(f"only {len(products)} products: expected over {MIN_PRODUCTS}")
    return products, {"records": records, "country": skipped_country, "bad_code": skipped_code,
                      "empty": skipped_empty, "with_values": len(values)}


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("folder", help="the unzipped FoodData_Central_branded_food_csv_<date> folder")
    parser.add_argument("--release", required=True, help="the download's release date, YYYY-MM-DD")
    args = parser.parse_args()
    try:
        datetime.date.fromisoformat(args.release)
    except ValueError:
        labels.fail(f"--release {args.release!r} isn't YYYY-MM-DD")
    labels.self_test()
    products, counts = build(args.folder)
    header = [
        "USDA FoodData Central: branded foods sold in the US, as Forge bundles them for barcode lookup.",
        f"export: {args.release}",
        f"products: {len(products)}",
        "Source: U.S. Department of Agriculture, Agricultural Research Service. FoodData Central "
        "(https://fdc.nal.usda.gov), Branded Foods (Global Branded Food Products Database). Public domain (CC0 1.0).",
        f"Made by tools/barcodes/build_usda.py from FoodData_Central_branded_food_csv_{args.release}: US products, "
        "the newest record of each barcode, with a name or all four values. A label's cup is 240 ml.",
        labels.COLUMN_NOTES,
    ]
    labels.write_list(OUT_PATH, header, products)
    complete = sum(1 for r in products.values() if all(r[4:8]))
    with_serving = sum(1 for r in products.values() if r[8])
    flagged = sum(1 for r in products.values() if r[13])
    print(f"read {counts['records']:,} branded records; skipped {counts['country']:,} sold outside the US, "
          f"{counts['bad_code']:,} with a code that isn't a GTIN, {counts['empty']:,} with neither a name nor values")
    print(f"wrote {len(products):,} products ({complete:,} with all four values, {with_serving:,} with a label "
          f"serving, {flagged:,} flagged) to {os.path.relpath(OUT_PATH, REPO)} ({os.path.getsize(OUT_PATH):,} bytes)")


if __name__ == "__main__":
    main()
