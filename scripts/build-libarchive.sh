#!/bin/bash
#
# Builds a static libarchive into Vendor/libarchive.
#
# zlib, bzip2, iconv and libxml2 ship with macOS, but the SDK carries no headers
# for liblzma (xz) or libzstd. Without those headers libarchive silently drops
# xz/zstd support and falls back to shelling out to an `xz` binary that a normal
# user's Mac does not have — so we link Homebrew's static builds instead and copy
# them next to libarchive.a, keeping the finished app self-contained.

set -euo pipefail

VERSION="${LIBARCHIVE_VERSION:-3.8.1}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$ROOT/Vendor/libarchive"
WORK="$ROOT/Vendor/.build"
TARBALL="libarchive-$VERSION.tar.gz"
URL="https://github.com/libarchive/libarchive/releases/download/v$VERSION/$TARBALL"

echo "==> libarchive $VERSION"

# --- optional compressors -----------------------------------------------------

EXTRA_CPPFLAGS=""
EXTRA_LDFLAGS=""
BUNDLED_LIBS=()
CONFIGURE_EXTRA=()

for formula in xz zstd lz4; do
  case "$formula" in
    xz)   lib="liblzma.a"  flag="--with-lzma"  ;;
    zstd) lib="libzstd.a"  flag="--with-zstd"  ;;
    lz4)  lib="liblz4.a"   flag="--with-lz4"   ;;
  esac

  prefix="$(brew --prefix "$formula" 2>/dev/null || true)"
  if [ -n "$prefix" ] && [ -f "$prefix/lib/$lib" ]; then
    echo "--> $formula bulundu: $prefix"
    EXTRA_CPPFLAGS="$EXTRA_CPPFLAGS -I$prefix/include"
    EXTRA_LDFLAGS="$EXTRA_LDFLAGS -L$prefix/lib"
    BUNDLED_LIBS+=("$prefix/lib/$lib")
    CONFIGURE_EXTRA+=("$flag")
  else
    echo "--> $formula yok, o biçim devre dışı kalacak (brew install $formula)"
    CONFIGURE_EXTRA+=("--without-${flag#--with-}")
  fi
done

# --- fetch --------------------------------------------------------------------

mkdir -p "$WORK"
cd "$WORK"

if [ ! -f "$TARBALL" ]; then
  echo "--> indiriliyor: $URL"
  curl -fL --proto '=https' --tlsv1.2 -o "$TARBALL" "$URL"
fi
echo "--> sha256: $(shasum -a 256 "$TARBALL" | cut -d' ' -f1)"

rm -rf "libarchive-$VERSION"
tar xzf "$TARBALL"
cd "libarchive-$VERSION"

# --- build --------------------------------------------------------------------

echo "--> configure"
./configure \
  --prefix="$VENDOR" \
  --enable-static \
  --disable-shared \
  --disable-bsdtar \
  --disable-bsdcpio \
  --disable-bsdcat \
  --disable-bsdunzip \
  --without-openssl \
  --with-zlib \
  --with-bz2lib \
  --with-iconv \
  --with-xml2 \
  "${CONFIGURE_EXTRA[@]}" \
  CFLAGS="-O2 -mmacosx-version-min=14.0" \
  CPPFLAGS="$EXTRA_CPPFLAGS" \
  LDFLAGS="$EXTRA_LDFLAGS" \
  >/dev/null

echo "--> make"
make -j"$(sysctl -n hw.ncpu)" >/dev/null
make install >/dev/null

# Keep every static dependency in one directory so Xcode needs a single
# LIBRARY_SEARCH_PATHS entry and the app links nothing from /opt/homebrew.
for lib in "${BUNDLED_LIBS[@]:-}"; do
  [ -n "$lib" ] && cp "$lib" "$VENDOR/lib/"
done

# --- verify -------------------------------------------------------------------

echo
echo "==> hazır: $VENDOR/lib/libarchive.a ($(du -h "$VENDOR/lib/libarchive.a" | cut -f1))"
echo
echo "Derlenen destek:"

check_define() {
  if grep -q "^#define $1 1" config.h; then
    echo "  ✓ $2"
  else
    echo "  ✗ $2 — DEVRE DIŞI"
  fi
}

check_define HAVE_ZLIB_H   "zlib (zip, gzip)"
check_define HAVE_BZLIB_H  "bzip2"
check_define HAVE_LZMA_H   "xz / lzma"
check_define HAVE_ZSTD_H   "zstd"
check_define HAVE_LZ4_H    "lz4"

if grep -q "ARCHIVE_CRYPTOR_USE_Apple_CommonCrypto" libarchive/archive_cryptor_private.h; then
  echo "  ✓ AES-256 (Apple CommonCrypto)"
else
  echo "  ✗ AES-256 — DEVRE DIŞI"
fi

echo
echo "Kopyalanan statik bağımlılıklar:"
ls -1 "$VENDOR/lib/"*.a | sed 's|.*/|  |'
