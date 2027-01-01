#!/bin/bash
#
# Fails when a user-visible string has no English translation.
#
# The compiler writes a .stringsdata file for every source file it localises;
# those are the ground truth for "what needs translating". This compares them
# against Localizable.xcstrings, so a newly added Turkish literal cannot reach a
# release with an empty English column.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CATALOG="$ROOT/Stash/Resources/Localizable.xcstrings"
# Derleme çıktısı proje dizininin dışında; yeri Makefile ile aynı kuralla bulunur.
DERIVED="${DERIVED:-$HOME/Library/Developer/Xcode/DerivedData/Stash}"
BUILD="$DERIVED/Build/Intermediates.noindex"

if [ ! -d "$BUILD" ]; then
  echo "Önce derleyin: make build" >&2
  exit 1
fi

python3 - "$CATALOG" "$BUILD" <<'PY'
import json, glob, os, re, sys

catalog_path, build_dir = sys.argv[1], sys.argv[2]

def keys_of(entries):
    if isinstance(entries, dict):
        return list(entries.keys())
    found = []
    for entry in entries:
        if isinstance(entry, dict):
            for field in ("key", "formatString", "value"):
                if field in entry:
                    found.append(entry[field])
                    break
    return found

wanted = set()
for path in glob.glob(os.path.join(build_dir, "**", "*.stringsdata"), recursive=True):
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
    for _, entries in data.get("tables", {}).items():
        wanted.update(keys_of(entries))

catalog = json.load(open(catalog_path, encoding="utf-8"))
strings = catalog.get("strings", {})

def translated(key):
    english = strings.get(key, {}).get("localizations", {}).get("en")
    if not english:
        return False
    if "stringUnit" in english:
        return bool(english["stringUnit"].get("value"))
    variations = english.get("variations", {}).get("plural", {})
    return bool(variations) and all(v.get("stringUnit", {}).get("value") for v in variations.values())

# Bir de ters yön: koda gömülü kalmış, hiç yerelleştirilemeyen Türkçe metinler.
# Bunlar katalogda görünmez çünkü derleyici onları hiç görmez.
PH = "\x01"
normalized = {re.sub(r"%(?:@|lld|d|ld)", PH, k) for k in wanted}
literal = re.compile(r'"((?:[^"\\]|\\.)*)"')
TURKISH = "çğıöşüÇĞİÖŞÜ"
stranded = []
for path in glob.glob("Stash/**/*.swift", recursive=True) + glob.glob("StashFinder/**/*.swift", recursive=True):
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        if line.lstrip().startswith("//"):
            continue
        for match in literal.finditer(line):
            text = match.group(1)
            if not any(character in TURKISH for character in text):
                continue
            folded = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", PH, text).replace('\\"', '"')
            if folded not in normalized:
                stranded.append((f"{os.path.basename(path)}:{number}", text))

missing = sorted(k for k in wanted if not translated(k))
unused = sorted(k for k in strings if k not in wanted)

print(f"{len(wanted)} metin çıkarıldı, {len(wanted) - len(missing)} tanesi çevrili")
for key in unused:
    print(f"  kullanılmıyor: {key}")
if stranded:
    print("\nKODA GÖMÜLÜ KALMIŞ (String(localized:) eksik):")
    for where, text in stranded:
        print(f"  {where:30} {text}")
if missing:
    print("\nİNGİLİZCE ÇEVİRİSİ YOK:")
    for key in missing:
        print(f"  {key}")
if missing or stranded:
    sys.exit(1)
print("tamam — çevirisi eksik metin yok")
PY
