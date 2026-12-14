"""Label parsing shared by Forge's barcode-list builders (build_off.py,
build_usda.py): the serving a label states, the weight of one piece or one
millilitre that follows from its household measure, the problems worth
flagging, and how the list file is written. The app reads the lists with
BarcodeDatabase.swift; OpenFoodFactsLookup.swift ports these rules for the
online lookup, so a change here goes there too (and into both tests).
"""

import math
import os
import re
import struct
import sys
import zlib

COLUMNS = ["code", "name", "brand", "per", "kcal", "protein", "carbs", "fat",
           "serving", "household", "piece_g", "piece", "ml_g", "issues"]
MAX_NAME = 150   # Validation.maxFoodNameLength
MAX_BRAND = 60
MAX_SERVING = 2000  # ServingUnit.maxAmount for g and ml
# Label measures. A cup is 250 mL on Canadian labels and 240 mL on US ones
# (household_weights takes it); 1 tbsp = 15 mL and 1 tsp = 5 mL on both.
CANADIAN_CUP_ML = 250.0
US_CUP_ML = 240.0
VOLUME_WORDS = [
    (r"(?:cups?|tasses?)", None),  # the label's cup: cup_ml
    (r"(?:tbsp\.?|tablespoons?|c\. ?à ?soupe|c\. ?à ?s\.?|cuill[eè]res? à soupe|cs)", 15.0),
    (r"(?:tsp\.?|teaspoons?|c\. ?à ?thé|c\. ?à ?café|c\. ?à ?c\.?|cuill[eè]res? à (?:thé|café)|cc)", 5.0),
    (r"(?:fl\.? ?oz|oza)", 29.5735),  # OZA: GS1's code for a fluid ounce
    (r"(?:ml)", 1.0),
    (r"(?:cl)", 10.0),
    (r"(?:l)", 1000.0),
]
MASS_WORDS = {"g", "gr", "grm", "gm", "gram", "grams", "gramme", "grammes", "kg", "oz", "onz", "ounce", "ounces",
              "lb", "lbs", "mg"}  # GRM, ONZ: GS1's codes for a gram and an ounce
# After a volume word, words that still mean that volume ("1/4 cup dry").
VOLUME_QUALIFIERS = {"dry", "packed", "uncooked", "unprepared", "mix", "powder", "drained"}
# Words that name a share of the product, not a piece of it.
NOT_PIECES = {"portion", "portions", "serving", "servings", "part", "parts", "partie", "parties",
              "-", "m", "o", "x", "dry", "prepared", "préparé", "amount per serving", "none"}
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
    sys.exit(f"{os.path.basename(sys.argv[0])}: {message}")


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


def household_weights(household, amount, unit, cup_ml=CANADIAN_CUP_ML):
    """From the label's household measure and its metric amount: (piece_g, piece)
    and ml_g. Only for a serving in grams: a serving in ml needs a density to
    weigh a piece, and converts to cups by itself. A label's cup is cup_ml."""
    household = household.split("|")[0].strip()  # USDA: "13 pieces | about"
    if unit != "g" or not household:
        return None, None, None
    m = LEADING_COUNT_RE.match(household)
    count = number(m.group(1)) if m and m.group(1) else 1.0
    noun = (m.group(2) if m else household).strip().strip(".,:;").strip()
    if not count or count <= 0 or not noun:
        return None, None, None
    noun = re.sub(r"^(?:of|de|d')\s+", "", noun, flags=re.IGNORECASE)
    noun = re.sub(r"\s+(?:of|de|d')$", "", noun, flags=re.IGNORECASE).lower()
    lower = noun
    words = lower.split(" ")
    if len(words) > 1 and all(w in VOLUME_QUALIFIERS for w in words[1:]):
        lower = words[0]
    for pattern, ml in VOLUME_WORDS:
        ml = ml or cup_ml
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


SMALL_WORDS = {"a", "an", "and", "as", "at", "by", "de", "du", "for", "in", "of", "on", "or", "the", "to", "with", "w/"}


def title_case(text):
    """ALL-CAPS text ("KELLOGG'S FROSTED FLAKES CEREAL") in title case
    ("Kellogg's Frosted Flakes Cereal"); anything with a lower-case letter
    is left as written. Words holding a digit go lower case ("12OZ" → "12oz")."""
    if not any(c.isalpha() for c in text) or any(c.islower() for c in text):
        return text
    words = []
    for i, word in enumerate(text.split(" ")):
        lower = word.lower()
        if any(c.isdigit() for c in word):
            words.append(lower)
        elif i > 0 and lower in SMALL_WORDS:
            words.append(lower)
        else:
            words.append("-".join(part[:1].upper() + part[1:] for part in lower.split("-")))
    return " ".join(words)


MAGIC = b"FORGEBL1"
BLOCK_BYTES = 32 * 1024
INDEX_ENTRY = struct.Struct("<14sIII")  # first key, offset, compressed length, raw length


def write_list(path, header, products):
    """The list file Forge reads (BarcodeDatabase.swift, ProductList):

        MAGIC, u32 header length, the header text ('#' lines, then the column
        names), u32 block count, one INDEX_ENTRY per block, then the blocks:
        raw DEFLATE, each about BLOCK_BYTES of whole product lines ("\n"-ended),
        sorted by barcode. Offsets count from the start of the blocks.

    A lookup unpacks one block, so nothing is loaded up front. Refuses a tab or
    line break inside a field, then reads the file back and fails unless every
    line comes back as written."""
    for record in products.values():
        if len(record) != len(COLUMNS):
            fail(f"{record[0]} has {len(record)} fields")
        for value in record:
            if "\t" in value or "\n" in value:
                fail(f"a tab or line break survived in {record[0]}")
    lines = ["\t".join(products[key]).encode("utf-8") + b"\n" for key in sorted(products)]
    head = "\n".join([f"# {line}" for line in header] + ["\t".join(COLUMNS)]).encode("utf-8")
    blocks, index, chunk, first, offset = [], [], [], None, 0

    def flush():
        nonlocal chunk, first, offset
        raw = b"".join(chunk)
        packer = zlib.compressobj(9, zlib.DEFLATED, -15)
        packed = packer.compress(raw) + packer.flush()
        index.append(INDEX_ENTRY.pack(first, offset, len(packed), len(raw)))
        blocks.append(packed)
        offset += len(packed)
        chunk, first = [], None

    size = 0
    for line in lines:
        if first is None:
            first, size = line[:14], 0
        chunk.append(line)
        size += len(line)
        if size >= BLOCK_BYTES:
            flush()
    if chunk:
        flush()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(MAGIC + struct.pack("<I", len(head)) + head + struct.pack("<I", len(index)))
        f.write(b"".join(index))
        f.write(b"".join(blocks))
    _, back = read_list(path)
    if back != [line[:-1].decode("utf-8") for line in lines]:
        fail(f"{path} didn't read back as written")


def read_list(path):
    """(header text, product lines) of a list file written by write_list."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != MAGIC:
        fail(f"{path} isn't a Forge barcode list")
    (head_len,) = struct.unpack_from("<I", data, 8)
    head = data[12:12 + head_len].decode("utf-8")
    (count,) = struct.unpack_from("<I", data, 12 + head_len)
    at = 16 + head_len
    start = at + count * INDEX_ENTRY.size
    out = []
    for i in range(count):
        _, offset, packed, raw = INDEX_ENTRY.unpack_from(data, at + i * INDEX_ENTRY.size)
        block = zlib.decompress(data[start + offset:start + offset + packed], -15)
        if len(block) != raw:
            fail(f"{path}: block {i} is {len(block)} bytes, not {raw}")
        out.extend(block.decode("utf-8").split("\n")[:-1])
    return head, out


COLUMN_NOTES = ("code: the barcode (GTIN) zero-padded to 14 digits. per: kcal, protein, carbs and fat are per 100 g, "
                "or per 100 ml. serving: the label's serving in that unit; household: its household measure. "
                "piece_g / piece: grams in one piece and what a piece is (empty: a piece with no name); ml_g: grams "
                "in one ml. issues: range = an impossible value; energy = the calories don't match 4/4/9 from the "
                "macros; serving = an incomplete serving size; carbs, fat = their breakdown doesn't add up.")


def clean(text, limit):
    text = " ".join(text.replace("�", "").split())
    return text[:limit].rstrip()


def self_test():
    """The parsing rules, checked on every build: a wrong rule fails it.
    OpenFoodFactsLookupTests checks the Swift port against the same cases."""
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
    assert household_weights("1 cup", 60.0, "g", cup_ml=US_CUP_ML) == (None, None, 0.25)
    assert household_weights("1 ONZ", 28.0, "g") == (None, None, None)
    assert household_weights("8 OZA", 240.0, "g") == (None, None, 240.0 / (8 * 29.5735))
    assert household_weights("amount per serving", 30.0, "g") == (None, None, None)
    assert household_weights("50 GRM", 50.0, "g") == (None, None, None)
    assert household_weights("1 NONE", 50.0, "g") == (None, None, None)
    assert household_weights("13 pieces | about", 26.0, "g") == (2.0, "", None)
    assert household_weights("1/4 cup dry", 45.0, "g", cup_ml=US_CUP_ML) == (None, None, 0.75)
    assert title_case("KELLOGG'S FROSTED FLAKES CEREAL 12OZ") == "Kellogg's Frosted Flakes Cereal 12oz"
    assert title_case("CHIPS AND SALSA, SUGAR-FREE") == "Chips and Salsa, Sugar-Free"
    assert title_case("Oat Butt'r Spread") == "Oat Butt'r Spread"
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


if __name__ == "__main__":
    # python3 -I tools/barcodes/labels.py dump "Forge/Barcode Lists/usda-branded.fbl" > usda.tsv
    if len(sys.argv) == 3 and sys.argv[1] == "dump":
        head, lines = read_list(sys.argv[2])
        sys.stdout.write(head + "\n" + "\n".join(lines) + "\n")
    else:
        sys.exit("usage: labels.py dump <list.fbl>")
