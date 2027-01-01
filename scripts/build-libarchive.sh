#!/bin/bash
#
# Builds a static libarchive into Vendor/libarchive.
#
# zlib, bzip2, iconv and libxml2 ship with macOS, but the SDK carries no headers
# for liblzma (xz), libzstd or liblz4. Without those headers libarchive silently
# drops those formats and falls back to shelling out to binaries a normal user's
# Mac does not have — so they are built here, statically, and linked in.
#
# Built here rather than copied from Homebrew, which is what this did. Homebrew
# builds for the machine it is installed on: on a Mac running macOS 26 its
# liblzma and libzstd carry a minimum of 26.0, and linking those into an app that
# declares macOS 14.0 produces hundreds of linker warnings and a binary whose
# stated system requirement nobody has checked. Building from source with one
# deployment target means the claim in Info.plist is one the build enforces.

set -euo pipefail

VERSION="${LIBARCHIVE_VERSION:-3.8.1}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$ROOT/Vendor/libarchive"
# Autotools and libtool refuse to work from a path containing a space, and this
# project can sit anywhere — including a folder macOS itself named
# "Belgeler - Unknown". So everything is built and installed in a space-free
# directory and copied into Vendor/ at the end.
WORK="${VENDOR_BUILD_DIR:-${TMPDIR:-/tmp}}"
WORK="${WORK%/}/stash-vendor-build"
STAGE="$WORK/stage"
TARBALL="libarchive-$VERSION.tar.gz"
URL="https://github.com/libarchive/libarchive/releases/download/v$VERSION/$TARBALL"

echo "==> libarchive $VERSION"

# --- deployment target -------------------------------------------------------

# Must match project.yml's deploymentTarget. Everything below is compiled to it,
# and the check at the end refuses to ship anything that missed.
DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
export MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
VERSION_MIN="-mmacosx-version-min=$DEPLOYMENT_TARGET"

DEPS="$WORK/deps"
mkdir -p "$DEPS/lib" "$DEPS/include"

XZ_VERSION="${XZ_VERSION:-5.6.3}"
ZSTD_VERSION="${ZSTD_VERSION:-1.5.6}"
LZ4_VERSION="${LZ4_VERSION:-1.9.4}"

fetch() {                       # fetch <url> <tarball>
  mkdir -p "$WORK"
  if [ ! -f "$WORK/$2" ]; then
    echo "--> indiriliyor: $1"
    curl -fL --proto '=https' --tlsv1.2 -o "$WORK/$2" "$1"
  fi
  echo "    sha256: $(shasum -a 256 "$WORK/$2" | cut -d' ' -f1)"
  rm -rf "$WORK/${2%.tar.gz}"
  tar xzf "$WORK/$2" -C "$WORK"
}

build_xz() {
  [ -f "$DEPS/lib/liblzma.a" ] && return 0
  echo "==> xz $XZ_VERSION"
  fetch "https://github.com/tukaani-project/xz/releases/download/v$XZ_VERSION/xz-$XZ_VERSION.tar.gz" \
        "xz-$XZ_VERSION.tar.gz"
  (
    cd "$WORK/xz-$XZ_VERSION"
    ./configure --prefix="$DEPS" --disable-shared --enable-static \
      --disable-xz --disable-xzdec --disable-lzmadec --disable-lzmainfo \
      --disable-lzma-links --disable-scripts --disable-doc --disable-nls \
      CFLAGS="-O2 $VERSION_MIN" >/dev/null
    make -j"$(sysctl -n hw.ncpu)" >/dev/null
    make install >/dev/null
  )
}

build_zstd() {
  [ -f "$DEPS/lib/libzstd.a" ] && return 0
  echo "==> zstd $ZSTD_VERSION"
  fetch "https://github.com/facebook/zstd/releases/download/v$ZSTD_VERSION/zstd-$ZSTD_VERSION.tar.gz" \
        "zstd-$ZSTD_VERSION.tar.gz"
  (
    cd "$WORK/zstd-$ZSTD_VERSION/lib"
    make -j"$(sysctl -n hw.ncpu)" libzstd.a CFLAGS="-O2 $VERSION_MIN" >/dev/null
    cp libzstd.a "$DEPS/lib/"
    cp zstd.h zdict.h zstd_errors.h "$DEPS/include/"
  )
}

build_lz4() {
  [ -f "$DEPS/lib/liblz4.a" ] && return 0
  echo "==> lz4 $LZ4_VERSION"
  fetch "https://github.com/lz4/lz4/releases/download/v$LZ4_VERSION/lz4-$LZ4_VERSION.tar.gz" \
        "lz4-$LZ4_VERSION.tar.gz"
  (
    cd "$WORK/lz4-$LZ4_VERSION/lib"
    make -j"$(sysctl -n hw.ncpu)" liblz4.a CFLAGS="-O2 $VERSION_MIN" >/dev/null
    cp liblz4.a "$DEPS/lib/"
    cp lz4.h lz4hc.h lz4frame.h "$DEPS/include/"
  )
}

build_xz
build_zstd
build_lz4

EXTRA_CPPFLAGS="-I$DEPS/include"
EXTRA_LDFLAGS="-L$DEPS/lib"
BUNDLED_LIBS=("$DEPS/lib/liblzma.a" "$DEPS/lib/libzstd.a" "$DEPS/lib/liblz4.a")
CONFIGURE_EXTRA=("--with-lzma" "--with-zstd" "--with-lz4")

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
  --prefix="$STAGE" \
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
  CFLAGS="-O2 $VERSION_MIN" \
  CPPFLAGS="$EXTRA_CPPFLAGS" \
  LDFLAGS="$EXTRA_LDFLAGS" \
  >/dev/null

echo "--> make"
make -j"$(sysctl -n hw.ncpu)" >/dev/null
make install >/dev/null

# Now move the finished product into the project, where a space in the path is
# nobody's problem any more.
rm -rf "$VENDOR"
mkdir -p "$VENDOR"
cp -R "$STAGE/." "$VENDOR/"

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


# --- deployment target check --------------------------------------------------

# The whole point of building the compressors here is that this check can pass.
# A mismatch means the app would claim a system requirement its own objects do
# not meet, which only shows up on somebody else's older Mac.
echo
echo "Dağıtım hedefi denetimi (beklenen $DEPLOYMENT_TARGET):"
mismatch=0
for lib in "$VENDOR/lib/"*.a; do
  # `|| true`: pipefail açıkken eşleşmeyen bir grep tüm betiği öldürürdü ve
  # "minos okunamadı" durumu, uyumsuzluk kadar açıkça raporlanmalı.
  minos="$(otool -l "$lib" | grep -A3 LC_BUILD_VERSION | grep -m1 minos | awk '{print $2}' || true)"
  if [ "$minos" = "$DEPLOYMENT_TARGET" ]; then
    echo "  ✓ $(basename "$lib") → $minos"
  else
    echo "  ✗ $(basename "$lib") → ${minos:-bilinmiyor}"
    mismatch=1
  fi
done
if [ "$mismatch" -ne 0 ]; then
  echo "HATA: bir kitaplık $DEPLOYMENT_TARGET dışında derlenmiş." >&2
  exit 1
fi

echo
echo "Kopyalanan statik bağımlılıklar:"
ls -1 "$VENDOR/lib/"*.a | sed 's|.*/|  |'
