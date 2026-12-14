#!/usr/bin/env python3
"""Builds Forge's bundled copy of Health Canada's Canadian Nutrient File (CNF).

Meal Plans' Add Food searches this list offline. Only what Forge uses is kept:
each food's English and French names (plus Health Canada's alternate names, for
search), calories / protein / carbohydrate / fat per 100 g, and the household
measures that give a food a weight per piece ("1 large egg" = 52.61 g) or per
millilitre ("250 ml slices" = 158.503 g).

Usage (from the repo root):

    curl -sSL -o /tmp/cnf/cnf.zip "<CNF 2026 zip URL: see tools/cnf/README.md>"
    unzip -o /tmp/cnf/cnf.zip '*.csv' -d /tmp/cnf/x
    python3 -I tools/cnf/build_cnf_bundle.py /tmp/cnf/x

It writes Forge/Assets.xcassets/CanadianNutrientFile.dataset/cnf.json, one food
per line so a new edition diffs readably. Fails loudly on anything unexpected
rather than writing a partial file.

Source: Canadian Nutrient File, Health Canada, 2026. Contains information
licensed under the Open Government Licence – Canada.
"""

import csv
import json
import os
import re
import sys
from collections import defaultdict

EDITION = "2026"
PUBLISHED = "2026-05-14"
ENERGY_KCAL, PROTEIN, CARBS, FAT = "208", "203", "205", "204"
USER_DEFINED_MEASURE = "6"

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(REPO, "Forge", "Assets.xcassets", "CanadianNutrientFile.dataset")
OUT_FILE = "cnf.json"

NUMBER = r"(\d+(?:\.\d+)?|\d+/\d+)"
VOLUME_RE = re.compile(rf"^{NUMBER}\s*ml\b[\s,]*(.*)$", re.IGNORECASE)
MASS_RE = re.compile(rf"^{NUMBER}\s*g$", re.IGNORECASE)
COUNT_RE = re.compile(rf"^{NUMBER}\s+(\S.*)$")


def fail(message):
    sys.exit(f"build_cnf_bundle: {message}")


def read(folder, name):
    path = os.path.join(folder, f"{name}.csv")
    if not os.path.exists(path):
        fail(f"missing {path}")
    with open(path, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def number(text):
    if "/" in text:
        top, bottom = text.split("/")
        return float(top) / float(bottom)
    return float(text)


def parse_measure(label):
    """('volume', ml, form) | ('mass', g, '') | ('count', n, noun) | None (skipped)."""
    label = label.strip()
    if "food guide" in label.lower() or "guide alimentaire" in label.lower():
        return None  # duplicates another measure of the same food
    m = VOLUME_RE.match(label)
    if m:
        return ("volume", number(m.group(1)), m.group(2).strip())
    m = MASS_RE.match(label)
    if m:
        return ("mass", number(m.group(1)), "")
    m = COUNT_RE.match(label)
    if m:
        noun = m.group(2).strip()
        # "4.5oz cocktail" and similar never reach here (no space after the number);
        # a noun that is itself a unit ("2 oz") isn't a piece.
        if re.match(r"^(ml|g|oz|kg|l|cup|cups|tbsp|tsp)\b", noun, re.IGNORECASE):
            return None
        return ("count", number(m.group(1)), noun)
    return None  # "06-Jan", "8-14 seeds": not a usable measure


def rounded(value, places):
    r = round(value, places)
    return int(r) if r == int(r) else r


def main():
    if len(sys.argv) != 2:
        fail("usage: build_cnf_bundle.py <folder holding the CNF CSVs>")
    folder = sys.argv[1]

    foods = read(folder, "Food_Name")
    measure_names = {r["Measure_Code"]: r for r in read(folder, "Measure_Name")}

    nutrients = defaultdict(dict)
    for r in read(folder, "Nutrient_Amount"):
        if r["Nutrient_Code"] in (ENERGY_KCAL, PROTEIN, CARBS, FAT):
            nutrients[r["Food_Code"]][r["Nutrient_Code"]] = float(r["Nutrient_Amount"])

    measures = defaultdict(list)
    for r in read(folder, "Measure_Weight_Conversion"):
        if r["Measure_Type_Code"] == USER_DEFINED_MEASURE:
            measures[r["Food_Code"]].append((r["Measure_Code"], float(r["Measure_Weight_Conversion"])))

    out = []
    skipped_labels = defaultdict(int)
    orphan_measures = 0
    for food in foods:
        code = food["Food_Code"]
        n = nutrients.get(code, {})
        missing = [k for k in (ENERGY_KCAL, PROTEIN, CARBS, FAT) if k not in n]
        if missing:
            fail(f"food {code} has no value for nutrient(s) {missing}")

        pieces, volumes = [], {}
        for measure_code, grams in measures.get(code, []):
            name = measure_names.get(measure_code)
            if name is None:
                orphan_measures += 1
                continue
            label_en = name["Measure_Description_and_Unit_EN"].strip()
            label_fr = name["Measure_Description_and_Unit_FR"].strip()
            parsed = parse_measure(label_en)
            if parsed is None:
                skipped_labels[label_en] += 1
                continue
            kind, amount, rest = parsed
            if amount <= 0 or grams <= 0:
                skipped_labels[label_en] += 1
                continue
            if kind == "count":
                fr = COUNT_RE.match(label_fr)
                noun_fr = fr.group(2).strip() if fr else label_fr
                pieces.append({"n": amount, "en": rest, "fr": noun_fr, "g": grams / amount})
            elif kind == "volume":
                fr = VOLUME_RE.match(label_fr)
                form_fr = fr.group(2).strip() if fr else ""
                # Within one form, the largest measure gives the most precise density.
                current = volumes.get(rest.lower())
                if current is None or amount > current["ml"]:
                    volumes[rest.lower()] = {"ml": amount, "en": rest, "fr": form_fr, "gml": grams / amount}

        # Prefer "1 pita" over "1/2 pita" and "1 large egg" over "2 large eggs":
        # a measure of more or less than one piece is kept only when no single
        # piece weighs the same.
        singles = [p for p in pieces if p["n"] == 1]
        kept = list(singles)
        for p in pieces:
            if p["n"] != 1 and not any(abs(s["g"] - p["g"]) <= 0.01 * s["g"] for s in kept):
                kept.append(p)
        # The first piece is the one Forge offers first. Keep Health Canada's
        # first ("large egg", "1 breast") unless it is an extreme size
        # ("extra small" banana, "pee wee" egg): then a medium one if listed.
        if kept and re.search(r"small|pee wee|extra|jumbo", kept[0]["en"], re.IGNORECASE):
            medium = next((p for p in kept if re.search(r"\bmedium\b", p["en"], re.IGNORECASE)), None)
            if medium is not None:
                kept.remove(medium)
                kept.insert(0, medium)

        entry = {
            "c": int(code),
            "n": food["Food_Description_EN"].strip(),
            "nf": food["Food_Description_FR"].strip(),
            "g": int(food["CNF_Food_Group_Code"]),
            "m": [rounded(n[ENERGY_KCAL], 1), rounded(n[PROTEIN], 3), rounded(n[CARBS], 3), rounded(n[FAT], 3)],
        }
        alt_en = food["Alternate_Description_EN"].strip()
        alt_fr = food["Alternate_Description_FR"].strip()
        if alt_en:
            entry["a"] = alt_en
        if alt_fr:
            entry["af"] = alt_fr
        if kept:
            entry["p"] = [[p["en"], p["fr"], rounded(p["g"], 3)] for p in kept]
        if volumes:
            # The form-less measure ("250 ml") first, then forms in the file's order.
            forms = sorted(volumes.values(), key=lambda v: v["en"] != "")
            entry["v"] = [[v["en"], v["fr"], rounded(v["gml"], 5)] for v in forms]
        out.append(entry)

    if len(out) < 5000:
        fail(f"only {len(out)} foods: is this the full CNF?")
    out.sort(key=lambda e: e["c"])

    os.makedirs(OUT_DIR, exist_ok=True)
    body = ",\n".join(json.dumps(e, ensure_ascii=False, separators=(",", ":")) for e in out)
    document = (
        "{" + f'"edition":"{EDITION}","published":"{PUBLISHED}",'
        + '"source":"Canadian Nutrient File, Health Canada, 2026. Contains information licensed under the Open Government Licence – Canada.",'
        + '"units":"g = CNF food group; m = per 100 g edible portion: kcal, protein g, carbohydrate (total, by difference) g, fat (total lipids) g; p = [piece EN, piece FR, g per piece]; v = [form EN, form FR, g per ml]",'
        + '"foods":[\n' + body + "\n]}\n"
    )
    json.loads(document)  # never write something the app can't read
    with open(os.path.join(OUT_DIR, OUT_FILE), "w", encoding="utf-8") as f:
        f.write(document)
    contents = {
        "data": [{"filename": OUT_FILE, "idiom": "universal", "universal-type-identifier": "public.json"}],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(OUT_DIR, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(contents, f, indent=2)
        f.write("\n")

    with_pieces = sum(1 for e in out if "p" in e)
    with_volume = sum(1 for e in out if "v" in e)
    print(f"{len(out)} foods; {with_pieces} with a weight per piece, {with_volume} with a weight per ml")
    print(f"{len(document.encode('utf-8')):,} bytes -> {os.path.relpath(os.path.join(OUT_DIR, OUT_FILE), REPO)}")
    print(f"{orphan_measures} measure row(s) with no measure name skipped")
    print(f"{sum(skipped_labels.values())} measure row(s) skipped by label ({len(skipped_labels)} labels):")
    for label, count in sorted(skipped_labels.items(), key=lambda kv: -kv[1])[:40]:
        print(f"  {count:5d}  {label}")


if __name__ == "__main__":
    main()
