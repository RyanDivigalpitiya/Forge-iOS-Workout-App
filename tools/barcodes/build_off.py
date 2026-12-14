#!/usr/bin/env python3
"""Builds Forge's bundled copy of Open Food Facts' Canadian products.

Meal Plans' Add Food looks a scanned barcode up in this list offline. Only what
Forge uses is kept: each product's barcode, name and first brand; calories,
protein, carbohydrate and fat per 100 g (or per 100 ml); the label's serving in
grams or millilitres and its household measure ("2 slices", "1 cup"), from
which a weight per piece or per millilitre follows; and any data problem,
flagged rather than fixed.

Usage (from the repo root):

    curl -sSL -R -o /tmp/off/products.csv.gz \\
        https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz
    python3 -I tools/off/build_off_bundle.py /tmp/off/products.csv.gz --export-date 2026-12-12

--export-date is the export's Last-Modified date (curl -sIL on the URL shows
it). It writes Forge/Assets.xcassets/OpenFoodFactsCanada.dataset/off-canada.tsv,
sorted by barcode, one product per line. Fails loudly on anything unexpected
rather than writing a partial file.

Licence: the output is a derivative of the Open Food Facts database and is
itself under the Open Database License (ODbL) 1.0; its header says so, and the
app offers the file itself from Settings → Sources.
"""

import argparse
import csv
import datetime
import gzip
import io
import math
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(REPO, "Forge", "Assets.xcassets", "OpenFoodFactsCanada.dataset")
OUT_FILE = "off-canada.tsv"

COLUMNS = ["code", "name", "brand", "per", "kcal", "protein", "carbs", "fat",
           "serving", "household", "piece_g", "piece", "ml_g", "issues"]
NEEDED = ["code", "product_name", "brands", "countries_tags", "quantity", "serving_size",
          "serving_quantity", "energy-kcal_100g", "energy-kj_100g", "proteins_100g",
          "carbohydrates_100g", "carbohydrates-total_100g", "fat_100g", "data_quality_errors_tags"]

MAX_NAME = 150   # Validation.maxFoodNameLength
MAX_BRAND = 60
MAX_SERVING = 2000  # ServingUnit.maxAmount for g and ml
MIN_PRODUCTS = 100_000

# Canadian labels: 1 cup = 250 mL, 1 tbsp = 15 mL, 1 tsp = 5 mL.
VOLUME_WORDS = [
    (r"(?:cups?|tasses?)", 250.0),
    (r"(?:tbsp\.?|tablespoons?|c\. ?à ?soupe|c\. ?à ?s\.?|cuill[eè]res? à soupe|cs)", 15.0),
    (r"(?:tsp\.?|teaspoons?|c\. ?à ?thé|c\. ?à ?café|c\. ?à ?c\.?|cuill[eè]res? à (?:thé|café)|cc)", 5.0),
    (r"(?:fl\.? ?oz)", 29.5735),
    (r"(?:ml)", 1.0),
    (r"(?:cl)", 10.0),
    (r"(?:l)", 1000.0),
]
MASS_WORDS = {"g", "gr", "gram", "grams", "gramme", "grammes", "kg", "oz", "lb", "lbs", "mg"}
# Words that name a share of the product, not a piece of it.
NOT_PIECES = {"portion", "portions", "serving", "servings", "part", "parts", "partie", "parties",
              "-", "m", "o", "x", "dry", "prepared", "préparé"}
# Words for "a piece" with nothing more to say: the piece stays unnamed.
GENERIC_PIECES = {"ea", "ea.", "each", "pc", "pc.", "pcs", "pce", "pces", "unit", "units", "unité", "unités",
                  "piece", "pieces", "pièce", "pièces", "morceau", "morceaux", "item", "items"}
IRREGULAR = {"candies": "candy", "patties": "patty", "berries": "berry", "cherries": "cherry",
             "strawberries": "strawberry", "pastries": "pastry", "morceaux": "morceau",
             "gâteaux": "gâteau", "knives": "knife", "loaves": "loaf", "leaves": "leaf",
             "halves": "half", "potatoes": "potato", "tomatoes": "tomato", "boxes": "box",
             "pouches": "pouch", "sandwiches": "sandwich", "peaches": "peach", "dishes": "dish"}
FRACTIONS = {"½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1 / 3, "⅔": 2 / 3, "⅛": 0.125}

NUMBER = r"(\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?|[½¼¾⅓⅔⅛])"
METRIC_RE = re.compile(rf"{NUMBER}\s*(g|gr|grams?|grammes?|ml|cl|l)\b", re.IGNORECASE)
BRACKETED_RE = re.compile(rf"\(\s*{NUMBER}\s*(g|gr|grams?|grammes?|ml|cl|l)\s*\)", re.IGNORECASE)
LEADING_COUNT_RE = re.compile(rf"^(?:per|pour|par)?\s*{NUMBER}?\s*(.*)$", re.IGNORECASE)


def fail(message):
    sys.exit(f"build_off_bundle: {message}")


def number(text):
    text = text.strip()
    if text in FRACTIONS:
        return FRACTIONS[text]
    if " " in text:  # "1 1/2"
        whole, frac = text.split(None, 1)
        return float(whole) + number(frac)
    if "/" in text:
        top, bottom = text.split("/")
        return float(top) / float(bottom) if float(bottom) else None
    return float(text.replace(",", "."))


def metric_amount(value, unit):
    """(amount, 'g' | 'ml') from a number and its unit."""
    unit = unit.lower()
    if unit in ("g", "gr", "gram", "grams", "gramme", "grammes"):
        return value, "g"
    if unit == "ml":
        return value, "ml"
    if unit == "cl":
        return value * 10, "ml"
    if unit == "l":
        return value * 1000, "ml"
    raise ValueError(unit)


def singular(noun, count):
    if count is not None and abs(count - 1) < 1e-9:
        return noun
    words = noun.split(" ")
    last = words[-1]
    lower = last.lower()
    if lower in IRREGULAR:
        last = IRREGULAR[lower]
    elif len(lower) > 3 and lower.endswith("s") and not lower.endswith("ss"):
        last = last[:-1]
    return " ".join(words[:-1] + [last])


def household_weights(household, amount, unit):
    """From the label's household measure and its metric amount: (piece_g, piece)
    and ml_g. Only for a serving in grams: a serving in ml needs a density to
    weigh a piece, and converts to cups by itself."""
    if unit != "g" or not household:
        return None, None, None
    m = LEADING_COUNT_RE.match(household.strip())
    count = number(m.group(1)) if m and m.group(1) else 1.0
    noun = (m.group(2) if m else household).strip().strip(".,:;").strip()
    if not count or count <= 0 or not noun:
        return None, None, None
    noun = re.sub(r"^(?:of|de|d')\s+", "", noun, flags=re.IGNORECASE)
    noun = re.sub(r"\s+(?:of|de|d')$", "", noun, flags=re.IGNORECASE).lower()
    lower = noun
    for pattern, ml in VOLUME_WORDS:
        if re.fullmatch(pattern, lower):
            per_ml = amount / (count * ml)
            # Lighter than puffed cereal or heavier than honey: not a real measure.
            if 0.03 <= per_ml <= 2.0:
                return None, None, per_ml
            return None, None, None
    if lower in MASS_WORDS or lower in NOT_PIECES or "cm" in lower.split() or re.search(r"\d", lower):
        return None, None, None
    if len(noun) > 30:
        return None, None, None
    if lower in GENERIC_PIECES:
        return amount / count, "", None
    return amount / count, singular(noun, count), None


def parse_serving(serving_size, serving_quantity):
    """The label's serving: (amount, 'g' | 'ml', household) or None.

    Canadian labels give a household measure with the metric amount in
    brackets: "2 slices (79 g)", "1 cup (250 mL)". Take the bracketed amount
    (a label cup is 250 mL, never a US cup). Plain "30 g" has no household.
    When Open Food Facts' own parsed serving_quantity disagrees, the label text
    is ambiguous ("1 cup (54g) plus 125 ml Skim Milk"): no serving.
    """
    text = " ".join(serving_size.split())
    if not text:
        return None
    m = BRACKETED_RE.search(text)
    household = ""
    if m:
        household = text[:m.start()].strip()
    else:
        m = METRIC_RE.match(text)
        if not m or text[m.end():].strip():
            return None
    value = number(m.group(1))
    if value is None:
        return None
    amount, unit = metric_amount(value, m.group(2))
    if not (0.5 <= amount <= MAX_SERVING):
        return None
    if serving_quantity.strip():
        try:
            theirs = float(serving_quantity)
        except ValueError:
            theirs = None
        if theirs is not None and abs(theirs - amount) > max(0.51, amount * 0.01):
            return None
    return amount, unit, household


def basis_from_quantity(quantity):
    """'ml' when the package is sold by volume ("355 mL", "2 L"), else 'g'."""
    m = re.search(r"\d\s*(ml|cl|l|fl\.? ?oz)\b", quantity, re.IGNORECASE)
    return "ml" if m else "g"


def macro(row, key):
    text = row[key].strip()
    if not text:
        return None
    try:
        value = float(text)
    except ValueError:
        return None
    return value if math.isfinite(value) else None


ISSUE_ORDER = ["range", "energy", "serving", "carbs", "fat"]
MACRO_NUTRIENTS = {None, "fat", "proteins", "carbohydrates", "carbohydrates-total", "energy", "energy-kcal"}


def issue_for_tag(tag):
    """Open Food Facts' data-quality tag as one of Forge's issues, or None when
    it isn't about calories, protein, carbs, fat or the serving (salt, vegan
    labels, categories...). Values for the product as prepared aren't used."""
    tag = tag.strip()
    if tag.startswith("en:"):
        tag = tag[3:]
    if not tag or "-prepared-" in tag:
        return None
    if "energy-value" in tag:
        return "energy"
    m = re.search(r"value-(?:total-)?over-\d+(?:-(.+))?$", tag)
    if m:
        return "range" if m.group(1) in MACRO_NUTRIENTS else None
    if "negative" in tag and any(n in tag for n in ("fat", "protein", "carbohydrate", "energy")):
        return "range"
    if "serving-size" in tag or "serving-quantity" in tag:
        return "serving"
    if tag.endswith("greater-than-carbohydrates") or tag.endswith("greater-than-carbohydrates-total"):
        return "carbs"
    if tag.endswith("greater-than-fat"):
        return "fat"
    return None


def issues_for(kcal, protein, carbs, fat, quality_tags):
    """range: an impossible value; energy: the calories don't match 4/4/9 from
    the macros (within 20% or 20 kcal); serving, carbs, fat: Open Food Facts'
    own checks. Flagged for the user to check against the label, never fixed."""
    found = set()
    if None not in (kcal, protein, carbs, fat):
        if min(kcal, protein, carbs, fat) < 0 or max(protein, carbs, fat) > 100 \
                or protein + carbs + fat > 105 or kcal > 950:
            found.add("range")
        atwater = 4 * protein + 4 * carbs + 9 * fat
        if abs(kcal - atwater) > max(20.0, 0.2 * kcal):
            found.add("energy")
    for tag in quality_tags.split(","):
        issue = issue_for_tag(tag)
        if issue:
            found.add(issue)
    return [i for i in ISSUE_ORDER if i in found]


def fmt(value, places):
    if value is None:
        return ""
    text = f"{value:.{places}f}".rstrip("0").rstrip(".")
    return "0" if text in ("", "-0") else text


def clean(text, limit):
    text = " ".join(text.replace("�", "").split())
    return text[:limit].rstrip()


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
            fail(f"the export has no column {missing}")
        index = {k: header.index(k) for k in NEEDED}
        width = len(header)
        for row in reader:
            if len(row) != width:
                continue  # a broken line; counted by the caller
            yield {k: row[i] for k, i in index.items()}


def build(path, export_date):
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
        name = clean(row["product_name"], MAX_NAME)
        brand = clean(row["brands"].split(",")[0], MAX_BRAND)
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
        serving = parse_serving(row["serving_size"], row["serving_quantity"])
        per = serving[1] if serving else basis_from_quantity(row["quantity"])
        piece_g = piece = ml_g = None
        if serving:
            piece_g, piece, ml_g = household_weights(serving[2], serving[0], serving[1])
        issues = issues_for(kcal, protein, carbs, fat, row["data_quality_errors_tags"])
        record = [key, name, brand, per,
                  fmt(kcal, 1), fmt(protein, 2), fmt(carbs, 2), fmt(fat, 2),
                  fmt(serving[0], 2) if serving else "",
                  clean(serving[2], 40) if serving else "",
                  fmt(piece_g, 2), clean(piece or "", 30), fmt(ml_g, 4),
                  ";".join(issues)]
        # Open Food Facts keeps one product per code; codes that differ only
        # by leading zeros are the same GTIN, so keep the more complete one.
        if key in products:
            old = products[key]
            if sum(1 for v in old if v) >= sum(1 for v in record if v):
                continue
        products[key] = record

    if seen < 1_000_000:
        fail(f"only {seen} rows read: is this the full export?")
    if len(products) < MIN_PRODUCTS:
        fail(f"only {len(products)} Canadian products: expected over {MIN_PRODUCTS}")
    for record in products.values():
        for value in record:
            if "\t" in value or "\n" in value:
                fail(f"a tab or line break survived in {record[0]}")
    return products, {"rows": seen, "canadian": canadian, "bad_code": skipped_code, "empty": skipped_empty}


def write(products, export_date):
    os.makedirs(OUT_DIR, exist_ok=True)
    lines = [
        "# Open Food Facts: products sold in Canada, as Forge bundles them for barcode lookup.",
        f"# export: {export_date}",
        f"# products: {len(products)}",
        "# Contains information from Open Food Facts (https://world.openfoodfacts.org), available under the "
        "Open Database License (ODbL) 1.0: https://opendatacommons.org/licenses/odbl/1-0/",
        "# Individual contents are under the Database Contents License (DbCL) 1.0: "
        "https://opendatacommons.org/licenses/dbcl/1-0/",
        "# This extract is a derivative database, shared under the ODbL 1.0. Made by tools/off/build_off_bundle.py "
        "from en.openfoodfacts.org.products.csv.gz: products whose countries_tags include en:canada, with a name "
        "or all four values.",
        "# code: the barcode (GTIN) zero-padded to 14 digits. per: kcal, protein, carbs and fat are per 100 g, "
        "or per 100 ml. serving: the label's serving in that unit; household: its household measure. "
        "piece_g / piece: grams in one piece and what a piece is; ml_g: grams in one ml (a label cup is 250 ml). "
        "An empty piece is a piece with no name. issues: range = an impossible value; energy = the calories "
        "don't match 4/4/9 from the macros; serving = an incomplete serving size; carbs, fat = their breakdown "
        "doesn't add up (from Open Food Facts' own checks too).",
        "\t".join(COLUMNS),
    ]
    for key in sorted(products):
        lines.append("\t".join(products[key]))
    path = os.path.join(OUT_DIR, OUT_FILE)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    contents = (
        '{\n  "data" : [\n    {\n      "filename" : "%s",\n      "idiom" : "universal",\n'
        '      "universal-type-identifier" : "public.utf8-tab-separated-values-text"\n    }\n  ],\n'
        '  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n' % OUT_FILE
    )
    with open(os.path.join(OUT_DIR, "Contents.json"), "w", encoding="utf-8") as f:
        f.write(contents)
    return path


def self_test():
    """The parsing rules, checked on every run: a wrong rule fails the build."""
    assert parse_serving("2 slices (79 g)", "79") == (79.0, "g", "2 slices")
    assert parse_serving("1 cup (250 mL)", "250") == (250.0, "ml", "1 cup")
    assert parse_serving("30 g", "30") == (30.0, "g", "")
    assert parse_serving("1/4 de tasse (30 g)", "") == (30.0, "g", "1/4 de tasse")
    assert parse_serving("1 cup (54g) plus 125 ml Skim Milk", "125.0") is None
    assert parse_serving("1 portion (1 cup)", "") is None
    assert parse_serving("33 cl", "") == (330.0, "ml", "")
    assert parse_serving("2,5 g", "") == (2.5, "g", "")
    assert parse_serving("5000 g", "") is None
    assert household_weights("2 slices", 79.0, "g") == (39.5, "slice", None)
    assert household_weights("1 cup", 57.0, "g") == (None, None, 57.0 / 250)
    assert household_weights("2 c. à soupe", 32.0, "g") == (None, None, 32.0 / 30)
    assert household_weights("1/4 de tasse", 30.0, "g") == (None, None, 30.0 / 62.5)
    assert household_weights("0.2 bag", 50.0, "g") == (250.0, "bag", None)
    assert household_weights("1/6 of package", 85.0, "g") == (510.0, "package", None)
    assert household_weights("1 portion", 30.0, "g") == (None, None, None)
    assert household_weights("2.5 cm cube", 30.0, "g") == (None, None, None)
    assert household_weights("3 cookies", 30.0, "g") == (10.0, "cookie", None)
    assert household_weights("2 large eggs", 100.0, "g") == (50.0, "large egg", None)
    assert household_weights("4 tranches", 100.0, "g") == (25.0, "tranche", None)
    assert household_weights("1 bottle", 500.0, "ml") == (None, None, None)
    assert household_weights("½ cup", 62.5, "g") == (None, None, 0.5)
    assert basis_from_quantity("355 mL") == "ml" and basis_from_quantity("2 L") == "ml"
    assert basis_from_quantity("500 g") == "g" and basis_from_quantity("") == "g"
    assert household_weights("5 ea", 60.0, "g") == (12.0, "", None)
    assert household_weights("1 cube de", 30.0, "g") == (30.0, "cube", None)
    assert household_weights("2 Cookies", 30.0, "g") == (15.0, "cookie", None)
    assert issues_for(100, 10, 10, 2, "") == []
    assert issues_for(500, 10, 10, 2, "en:vegan-label-but-non-vegan-ingredient") == ["energy"]
    assert issues_for(100, 120, 0, 0, "") == ["range", "energy"]
    assert issue_for_tag("en:nutrition-packaging-as-sold-100g-value-over-105-sodium") is None
    assert issue_for_tag("en:nutrition-packaging-as-sold-100g-value-over-105-proteins") == "range"
    assert issue_for_tag("en:nutrition-packaging-as-sold-100g-value-total-over-105") == "range"
    assert issue_for_tag("en:nutrition-packaging-as-sold-serving-energy-value-in-kcal-does-not-match-value-in-kj") == "energy"
    assert issue_for_tag("en:nutrition-packaging-prepared-100g-energy-value-in-kcal-does-not-match-value-in-kj") is None
    assert issue_for_tag("en:nutrition-data-per-serving-missing-serving-size") == "serving"
    assert issue_for_tag("en:nutrition-packaging-as-sold-100g-sugars-plus-starch-greater-than-carbohydrates") == "carbs"
    assert issue_for_tag("en:nutrition-packaging-as-sold-serving-saturated-fat-greater-than-fat") == "fat"
    assert issue_for_tag("en:mutually-exclusive-tags-for-categories-dairies-and-labels-vegan") is None
    assert fmt(6.666666, 2) == "6.67" and fmt(165.0, 1) == "165" and fmt(0.0, 2) == "0"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("export", help="en.openfoodfacts.org.products.csv.gz (or the .csv)")
    parser.add_argument("--export-date", required=True, help="the export's Last-Modified date, YYYY-MM-DD")
    args = parser.parse_args()
    try:
        datetime.date.fromisoformat(args.export_date)
    except ValueError:
        fail(f"--export-date {args.export_date!r} isn't YYYY-MM-DD")
    self_test()
    products, counts = build(args.export, args.export_date)
    path = write(products, args.export_date)
    complete = sum(1 for r in products.values() if all(r[4:8]))
    with_serving = sum(1 for r in products.values() if r[8])
    flagged = sum(1 for r in products.values() if r[13])
    print(f"read {counts['rows']:,} rows, {counts['canadian']:,} Canadian; skipped {counts['bad_code']:,} "
          f"with a code that isn't a GTIN and {counts['empty']:,} with neither a name nor all four values")
    print(f"wrote {len(products):,} products ({complete:,} with all four values, {with_serving:,} with a label "
          f"serving, {flagged:,} flagged) to {os.path.relpath(path, REPO)} ({os.path.getsize(path):,} bytes)")


if __name__ == "__main__":
    main()
