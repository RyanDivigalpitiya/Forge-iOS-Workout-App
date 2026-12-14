#!/usr/bin/env python3
"""Builds Forge's bundled copy of Open Food Facts' Canadian products.

Scan Barcode looks a barcode up in this list first, offline. Kept per product:
barcode, name and first brand; calories, protein, carbohydrate and fat per 100 g
(or per 100 ml); the label's serving and household measure, and the weight per
piece or per millilitre that follows (a Canadian label's cup is 250 mL); data
problems, flagged rather than fixed (labels.py has the rules).

Usage (from the repo root; see README.md):

    python3 -I tools/barcodes/build_off.py /tmp/off/products.csv.gz --export-date 2026-12-12

--export-date is the export's Last-Modified date. Writes
"Forge/Barcode Lists/off-canada.fbl", sorted by barcode. Fails loudly rather
than writing a partial file.

Licence: the output is a derivative of the Open Food Facts database and is
itself under the Open Database License (ODbL) 1.0; its header says so, and the
app offers the file itself from Settings → Sources.
"""

import argparse
import csv
import datetime
import gzip
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import labels  # noqa: E402  (this folder's own module)

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_PATH = os.path.join(REPO, "Forge", "Barcode Lists", "off-canada.fbl")
NEEDED = ["code", "product_name", "brands", "countries_tags", "quantity", "serving_size",
          "serving_quantity", "energy-kcal_100g", "energy-kj_100g", "proteins_100g",
          "carbohydrates_100g", "carbohydrates-total_100g", "fat_100g", "data_quality_errors_tags"]
MIN_PRODUCTS = 100_000


def macro(row, key):
    text = row[key].strip()
    if not text:
        return None
    try:
        value = float(text)
    except ValueError:
        return None
    return value if value == value and abs(value) != float("inf") else None


def read_rows(path):
    """Rows of the export as dicts of NEEDED, decoding each line on its own
    (a few lines aren't UTF-8; they are read as Windows-1252)."""
    csv.field_size_limit(sys.maxsize)
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rb") as raw:
        def lines():
            for line in raw:
                line = line.replace(b"\0", b"")
                try:
                    yield line.decode("utf-8")
                except UnicodeDecodeError:
                    yield line.decode("cp1252", errors="replace")
        reader = csv.reader(lines(), delimiter="\t", quoting=csv.QUOTE_NONE)
        header = next(reader)
        missing = [k for k in NEEDED if k not in header]
        if missing:
            labels.fail(f"the export has no column {missing}")
        index = {k: header.index(k) for k in NEEDED}
        width = len(header)
        for row in reader:
            if len(row) != width:
                continue  # a broken line
            yield {k: row[i] for k, i in index.items()}


def build(path):
    products = {}
    seen = canadian = skipped_code = skipped_empty = 0
    for row in read_rows(path):
        seen += 1
        if "en:canada" not in row["countries_tags"].split(","):
            continue
        canadian += 1
        code = row["code"].strip()
        if not code.isdigit() or len(code) > 14 or int(code) == 0:
            skipped_code += 1
            continue
        key = code.zfill(14)
        name = labels.clean(row["product_name"], labels.MAX_NAME)
        brand = labels.clean(row["brands"].split(",")[0], labels.MAX_BRAND)
        kcal = macro(row, "energy-kcal_100g")
        if kcal is None:
            kj = macro(row, "energy-kj_100g")
            kcal = kj / 4.184 if kj is not None else None
        protein = macro(row, "proteins_100g")
        # Canadian labels give total carbohydrate; Open Food Facts keeps it
        # under carbohydrates-total when it was entered separately.
        carbs = macro(row, "carbohydrates-total_100g")
        if carbs is None:
            carbs = macro(row, "carbohydrates_100g")
        fat = macro(row, "fat_100g")
        complete = None not in (kcal, protein, carbs, fat)
        if not name and not complete:
            skipped_empty += 1
            continue
        serving = labels.parse_serving(row["serving_size"], row["serving_quantity"])
        per = serving[1] if serving else labels.basis_from_quantity(row["quantity"])
        piece_g = piece = ml_g = None
        if serving:
            piece_g, piece, ml_g = labels.household_weights(serving[2], serving[0], serving[1],
                                                            cup_ml=labels.CANADIAN_CUP_ML)
        issues = labels.issues_for(kcal, protein, carbs, fat, row["data_quality_errors_tags"])
        record = [key, name, brand, per,
                  labels.fmt(kcal, 1), labels.fmt(protein, 2), labels.fmt(carbs, 2), labels.fmt(fat, 2),
                  labels.fmt(serving[0], 2) if serving else "",
                  labels.clean(serving[2], 40) if serving else "",
                  labels.fmt(piece_g, 2), labels.clean(piece or "", 30), labels.fmt(ml_g, 4),
                  ";".join(issues)]
        # Open Food Facts keeps one product per code; codes that differ only
        # by leading zeros are the same GTIN, so keep the more complete one.
        if key in products and sum(1 for v in products[key] if v) >= sum(1 for v in record if v):
            continue
        products[key] = record

    if seen < 1_000_000:
        labels.fail(f"only {seen} rows read: is this the full export?")
    if len(products) < MIN_PRODUCTS:
        labels.fail(f"only {len(products)} Canadian products: expected over {MIN_PRODUCTS}")
    return products, {"rows": seen, "canadian": canadian, "bad_code": skipped_code, "empty": skipped_empty}


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("export", help="en.openfoodfacts.org.products.csv.gz (or the .csv)")
    parser.add_argument("--export-date", required=True, help="the export's Last-Modified date, YYYY-MM-DD")
    args = parser.parse_args()
    try:
        datetime.date.fromisoformat(args.export_date)
    except ValueError:
        labels.fail(f"--export-date {args.export_date!r} isn't YYYY-MM-DD")
    labels.self_test()
    products, counts = build(args.export)
    header = [
        "Open Food Facts: products sold in Canada, as Forge bundles them for barcode lookup.",
        f"export: {args.export_date}",
        f"products: {len(products)}",
        "Contains information from Open Food Facts (https://world.openfoodfacts.org), available under the "
        "Open Database License (ODbL) 1.0: https://opendatacommons.org/licenses/odbl/1-0/",
        "Individual contents are under the Database Contents License (DbCL) 1.0: "
        "https://opendatacommons.org/licenses/dbcl/1-0/",
        "This extract is a derivative database, shared under the ODbL 1.0. Made by tools/barcodes/build_off.py "
        "from en.openfoodfacts.org.products.csv.gz: products whose countries_tags include en:canada, with a name "
        "or all four values. A label's cup is 250 ml.",
        labels.COLUMN_NOTES,
    ]
    labels.write_list(OUT_PATH, header, products)
    complete = sum(1 for r in products.values() if all(r[4:8]))
    with_serving = sum(1 for r in products.values() if r[8])
    flagged = sum(1 for r in products.values() if r[13])
    print(f"read {counts['rows']:,} rows, {counts['canadian']:,} Canadian; skipped {counts['bad_code']:,} "
          f"with a code that isn't a GTIN and {counts['empty']:,} with neither a name nor all four values")
    print(f"wrote {len(products):,} products ({complete:,} with all four values, {with_serving:,} with a label "
          f"serving, {flagged:,} flagged) to {os.path.relpath(OUT_PATH, REPO)} ({os.path.getsize(OUT_PATH):,} bytes)")


if __name__ == "__main__":
    main()
