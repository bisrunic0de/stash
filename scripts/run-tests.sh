#!/bin/bash
#
# Builds and runs the Core round-trip tests against the vendored libarchive.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$ROOT/Vendor/libarchive"
# Deliberately under TMPDIR: on macOS that path runs through the /var -> /private/var
# symlink, which is what caught the extraction and entry-naming path bugs.
WORK="${TMPDIR:-/tmp}/stash-tests-$$"

if [ ! -f "$VENDOR/lib/libarchive.a" ]; then
  echo "libarchive derlenmemiş. Önce: ./scripts/build-libarchive.sh" >&2
  exit 1
fi

mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT

# A zip whose entry escapes the destination, for the path-traversal check.
python3 - "$WORK" <<'PY'
import sys, zipfile, os
with zipfile.ZipFile(os.path.join(sys.argv[1], "kotucu.zip"), "w") as z:
    z.writestr("zararsiz.txt", "iyi dosya")
    z.writestr("../KACTI.txt", "bu dosya hedefin disina cikmamali")
PY

echo "==> derleniyor"
xcrun swiftc -Onone \
  -import-objc-header "$ROOT/Stash/Stash-Bridging-Header.h" \
  -I "$VENDOR/include" -L "$VENDOR/lib" \
  -Xlinker -larchive -Xlinker -lz -Xlinker -lbz2 -Xlinker -liconv -Xlinker -lxml2 \
  -Xlinker -llzma -Xlinker -lzstd -Xlinker -llz4 \
  "$ROOT"/Stash/Core/*.swift "$ROOT/Stash/Model/StashCommand.swift" \
  "$ROOT/Tests/CoreSmoke/main.swift" \
  -o "$WORK/smoke"

echo "==> çalıştırılıyor (Homebrew PATH dışında)"
env PATH=/usr/bin:/bin "$WORK/smoke" "$WORK"

# ArchiveDocument katmanı: sarmalayıcıyı şeffaf açma yalnızca burada sınanabilir.
echo
echo "==> model katmanı derleniyor"
xcrun swiftc -Onone \
  -import-objc-header "$ROOT/Stash/Stash-Bridging-Header.h" \
  -I "$VENDOR/include" -L "$VENDOR/lib" \
  -Xlinker -larchive -Xlinker -lz -Xlinker -lbz2 -Xlinker -liconv -Xlinker -lxml2 \
  -Xlinker -llzma -Xlinker -lzstd -Xlinker -llz4 \
  "$ROOT"/Stash/Core/*.swift \
  "$ROOT/Stash/Model/ArchiveDocument.swift" "$ROOT/Stash/Model/Formatting.swift" \
  "$ROOT/Stash/UI/ArchiveTable.swift" \
  "$ROOT/Tests/DocumentSmoke/main.swift" \
  -o "$WORK/document"

echo "==> model katmanı çalıştırılıyor"
mkdir -p "$WORK/belge"
env PATH=/usr/bin:/bin "$WORK/document" "$WORK/belge"
