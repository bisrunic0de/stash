#!/bin/bash
#
# Packages Stash.app into a DMG for direct download.
#
# Signing and notarization are deliberately separate steps: they need an Apple
# Developer ID, and everything up to them can be built and checked without one.
# Run this with no certificate and you get a working DMG that Gatekeeper will
# warn about — which is exactly what you want to test the layout with.
#
#   ./scripts/make-dmg.sh                      # imzasız, yerel sınama için
#   SIGN_IDENTITY="Developer ID Application: Ad (TEAMID)" ./scripts/make-dmg.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="${DERIVED:-$HOME/Library/Developer/Xcode/DerivedData/Stash}"
CONFIGURATION="${CONFIGURATION:-Release}"
APP="$DERIVED/Build/Products/$CONFIGURATION/Stash.app"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

if [ ! -d "$APP" ]; then
  echo "Uygulama yok: $APP" >&2
  echo "Önce: make build CONFIGURATION=$CONFIGURATION" >&2
  exit 1
fi

# Dağıtılan paket her iki mimaride olmalı. Bu denetim olmadan, -destination
# unutulmuş bir derleme sessizce arm64-only bir DMG üretir ve hatayı ancak Intel
# Mac'i olan bir kullanıcı bildirir.
ARCHS_FOUND="$(lipo -archs "$APP/Contents/MacOS/Stash" 2>/dev/null || echo "?")"
for want in arm64 x86_64; do
  case " $ARCHS_FOUND " in
    *" $want "*) ;;
    *) echo "HATA: uygulamada $want yok (bulunan: $ARCHS_FOUND)" >&2
       echo "      make build CONFIGURATION=Release ile yeniden derleyin." >&2
       exit 1 ;;
  esac
done
echo "==> mimariler: $ARCHS_FOUND"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="$ROOT/dist"
DMG="$OUT/Stash-$VERSION.dmg"
mkdir -p "$OUT"

# --- sign ---------------------------------------------------------------------

if [ -n "$SIGN_IDENTITY" ]; then
  echo "==> imzalanıyor: $SIGN_IDENTITY"
  # Inside out: the extension is signed before the app that contains it, or the
  # app's seal covers a bundle that then changes underneath it.
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/StashFinder/StashFinder.entitlements" \
    --sign "$SIGN_IDENTITY" "$APP/Contents/PlugIns/StashFinder.appex"
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT/Stash/Stash.entitlements" \
    --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"

  # Xcode, yerel imzalarda hata ayıklayıcının bağlanmasına izin veren
  # get-task-allow yetkisini ekler. Notarization bunu taşıyan paketi reddeder.
  # Yeniden imzalama onu düşürüyor, ama buna güvenmek yerine denetliyoruz.
  if codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "get-task-allow"; then
    echo "HATA: imzalı pakette get-task-allow var; notarization bunu reddeder." >&2
    exit 1
  fi
  echo "    get-task-allow yok ✓"
else
  echo "==> imza kimliği verilmedi, ad-hoc imzayla devam ediliyor"
  echo "    (Gatekeeper uyarı verecek; yerleşimi sınamak için yeterli)"
fi

# --- stage --------------------------------------------------------------------

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# --- build --------------------------------------------------------------------

echo "==> DMG oluşturuluyor"
rm -f "$DMG"
hdiutil create \
  -volname "Stash $VERSION" \
  -srcfolder "$STAGE" \
  -format UDZO \
  -fs HFS+ \
  -quiet \
  "$DMG"

if [ -n "$SIGN_IDENTITY" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG"
fi

echo
echo "==> hazır: $DMG ($(du -h "$DMG" | cut -f1))"

# --- dağıtım notu -------------------------------------------------------------

if [ -z "$SIGN_IDENTITY" ]; then
  cat <<'NOTE'

Bu DMG imzasız ve dağıtılacak hâli bu. Apple Developer üyeliği alınmadığı için
imza ve notarization yok; bunun kullanıcıya maliyeti ilk açılışta tek seferlik
bir adım:

  Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç"

README bu adımı anlatıyor. Üyelik sonradan alınırsa imzalama hattı hazır:

  SIGN_IDENTITY="Developer ID Application: ... (TEAMID)" ./scripts/make-dmg.sh
NOTE
fi
