#!/bin/bash
#
# Builds xz, zstd, lz4 and libarchive into Vendor/libarchive as universal
# static libraries (arm64 + x86_64).
#
# macOS ships zlib, bzip2, iconv and libxml2 with headers, but carries none for
# liblzma, libzstd or liblz4. Without those headers libarchive silently drops
# those formats and falls back to shelling out to binaries a normal user's Mac
# does not have.
#
# Built here rather than copied from Homebrew. Homebrew builds for the machine
# it sits on: on a Mac running macOS 26 its liblzma is marked minimum 26.0, and
# linking that into an app that claims macOS 14.0 yields a binary whose stated
# requirement nobody checked — a failure that only appears on somebody else's
# older Mac. Building from source means the claim in Info.plist is one the build
# enforces, for both architectures.
#
# Universal matters because Stash is downloaded, not installed by a developer:
# macOS 14 still runs on Intel Macs, and an arm64-only build simply refuses to
# open there.

set -euo pipefail

VERSION="${LIBARCHIVE_VERSION:-3.8.1}"
XZ_VERSION="${XZ_VERSION:-5.6.3}"
ZSTD_VERSION="${ZSTD_VERSION:-1.5.6}"
LZ4_VERSION="${LZ4_VERSION:-1.9.4}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR="$ROOT/Vendor/libarchive"

# Autotools and libtool refuse to work from a path containing a space, and this
# project can sit anywhere — including a folder macOS itself named
# "Belgeler - Unknown". Everything is built in a space-free directory and copied
# into Vendor/ at the end.
WORK="${VENDOR_BUILD_DIR:-${TMPDIR:-/tmp}}"
WORK="${WORK%/}/stash-vendor-build"

# Must match project.yml's deploymentTarget. The check at the end refuses to
# ship anything that missed it.
DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
export MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"

ARCHES=(arm64 x86_64)

mkdir -p "$WORK"

# --- sources ------------------------------------------------------------------

fetch() {                       # fetch <url> <tarball> <dir>
  if [ ! -f "$WORK/$2" ]; then
    echo "--> indiriliyor: $1"
    curl -fL --proto '=https' --tlsv1.2 -o "$WORK/$2" "$1"
  fi
  echo "    sha256: $(shasum -a 256 "$WORK/$2" | cut -d' ' -f1)"
  rm -rf "${@:3}"
}

# Each architecture gets its own unpacked copy: autotools leaves generated
# headers and object files behind, and reusing a tree across architectures
# produces a library that links but crashes.
unpack() {                      # unpack <tarball> <dir-name> <arch>
  rm -rf "$WORK/$3/$2"
  mkdir -p "$WORK/$3"
  tar xzf "$WORK/$1" -C "$WORK/$3"
}

# --- per-architecture builds ---------------------------------------------------

build_arch() {                  # build_arch <arch>
  local arch="$1"
  local deps="$WORK/$arch/deps"
  local flags="-O2 -arch $arch -mmacosx-version-min=$DEPLOYMENT_TARGET"
  local host="$arch-apple-darwin"
  [ "$arch" = "arm64" ] && host="aarch64-apple-darwin"

  mkdir -p "$deps/lib" "$deps/include"
  echo "==> $arch"

  if [ ! -f "$deps/lib/liblzma.a" ]; then
    echo "--> xz $XZ_VERSION ($arch)"
    unpack "xz-$XZ_VERSION.tar.gz" "xz-$XZ_VERSION" "$arch"
    (
      cd "$WORK/$arch/xz-$XZ_VERSION"
      ./configure --prefix="$deps" --host="$host" --disable-shared --enable-static \
        --disable-xz --disable-xzdec --disable-lzmadec --disable-lzmainfo \
        --disable-lzma-links --disable-scripts --disable-doc --disable-nls \
        CFLAGS="$flags" >/dev/null
      make -j"$(sysctl -n hw.ncpu)" >/dev/null
      make install >/dev/null
    )
  fi

  if [ ! -f "$deps/lib/libzstd.a" ]; then
    echo "--> zstd $ZSTD_VERSION ($arch)"
    unpack "zstd-$ZSTD_VERSION.tar.gz" "zstd-$ZSTD_VERSION" "$arch"
    (
      cd "$WORK/$arch/zstd-$ZSTD_VERSION/lib"
      make -j"$(sysctl -n hw.ncpu)" libzstd.a CFLAGS="$flags" >/dev/null
      cp libzstd.a "$deps/lib/"
      cp zstd.h zdict.h zstd_errors.h "$deps/include/"
    )
  fi

  if [ ! -f "$deps/lib/liblz4.a" ]; then
    echo "--> lz4 $LZ4_VERSION ($arch)"
    unpack "lz4-$LZ4_VERSION.tar.gz" "lz4-$LZ4_VERSION" "$arch"
    (
      cd "$WORK/$arch/lz4-$LZ4_VERSION/lib"
      make -j"$(sysctl -n hw.ncpu)" liblz4.a CFLAGS="$flags" >/dev/null
      cp liblz4.a "$deps/lib/"
      cp lz4.h lz4hc.h lz4frame.h "$deps/include/"
    )
  fi

  if [ ! -f "$WORK/$arch/stage/lib/libarchive.a" ]; then
    echo "--> libarchive $VERSION ($arch)"
    unpack "$TARBALL" "libarchive-$VERSION" "$arch"
    (
      cd "$WORK/$arch/libarchive-$VERSION"
      ./configure --prefix="$WORK/$arch/stage" --host="$host" \
        --enable-static --disable-shared \
        --disable-bsdtar --disable-bsdcpio --disable-bsdcat --disable-bsdunzip \
        --without-openssl --with-zlib --with-bz2lib --with-iconv --with-xml2 \
        --with-lzma --with-zstd --with-lz4 \
        CFLAGS="$flags" \
        CPPFLAGS="-I$deps/include" \
        LDFLAGS="-L$deps/lib" \
        >/dev/null
      make -j"$(sysctl -n hw.ncpu)" >/dev/null
      make install >/dev/null
      cp config.h "$WORK/$arch/config.h"
    )
  fi
}

TARBALL="libarchive-$VERSION.tar.gz"

echo "==> kaynaklar"
fetch "https://github.com/libarchive/libarchive/releases/download/v$VERSION/$TARBALL" "$TARBALL"
fetch "https://github.com/tukaani-project/xz/releases/download/v$XZ_VERSION/xz-$XZ_VERSION.tar.gz" "xz-$XZ_VERSION.tar.gz"
fetch "https://github.com/facebook/zstd/releases/download/v$ZSTD_VERSION/zstd-$ZSTD_VERSION.tar.gz" "zstd-$ZSTD_VERSION.tar.gz"
fetch "https://github.com/lz4/lz4/releases/download/v$LZ4_VERSION/lz4-$LZ4_VERSION.tar.gz" "lz4-$LZ4_VERSION.tar.gz"

for arch in "${ARCHES[@]}"; do
  build_arch "$arch"
done

# --- combine -------------------------------------------------------------------

echo "==> mimariler birleştiriliyor"
rm -rf "$VENDOR"
mkdir -p "$VENDOR/lib" "$VENDOR/include"

# Headers are identical across architectures; take one set.
cp -R "$WORK/${ARCHES[0]}/stage/include/." "$VENDOR/include/"
cp -R "$WORK/${ARCHES[0]}/deps/include/." "$VENDOR/include/"

for lib in libarchive liblzma libzstd liblz4; do
  inputs=()
  for arch in "${ARCHES[@]}"; do
    if [ -f "$WORK/$arch/stage/lib/$lib.a" ]; then
      inputs+=("$WORK/$arch/stage/lib/$lib.a")
    else
      inputs+=("$WORK/$arch/deps/lib/$lib.a")
    fi
  done
  lipo -create "${inputs[@]}" -output "$VENDOR/lib/$lib.a"
done

# --- verify --------------------------------------------------------------------

echo
echo "==> hazır: $VENDOR/lib/libarchive.a ($(du -h "$VENDOR/lib/libarchive.a" | cut -f1))"
echo
echo "Derlenen destek:"

check_define() {
  if grep -q "^#define $1 1" "$WORK/${ARCHES[0]}/config.h"; then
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

if grep -q "ARCHIVE_CRYPTOR_USE_Apple_CommonCrypto" \
     "$WORK/${ARCHES[0]}/libarchive-$VERSION/libarchive/archive_cryptor_private.h"; then
  echo "  ✓ AES-256 (Apple CommonCrypto)"
else
  echo "  ✗ AES-256 — DEVRE DIŞI"
fi

echo
echo "Mimari ve dağıtım hedefi denetimi (beklenen: ${ARCHES[*]} @ $DEPLOYMENT_TARGET):"
fail=0
for lib in "$VENDOR/lib/"*.a; do
  name="$(basename "$lib")"
  archs="$(lipo -archs "$lib" 2>/dev/null || echo "?")"

  missing=""
  for want in "${ARCHES[@]}"; do
    case " $archs " in *" $want "*) ;; *) missing="$missing $want" ;; esac
  done

  # Every slice must agree on the deployment target, not just the first one.
  # `|| true`: pipefail is on, and an unmatched grep would kill the script —
  # "could not read minos" deserves the same loud report as a mismatch.
  bad_target=""
  for value in $(otool -l "$lib" 2>/dev/null | grep -A3 LC_BUILD_VERSION | grep minos | awk '{print $2}' | sort -u || true); do
    [ "$value" = "$DEPLOYMENT_TARGET" ] || bad_target="$bad_target $value"
  done

  if [ -z "$missing" ] && [ -z "$bad_target" ]; then
    echo "  ✓ $name → $archs @ $DEPLOYMENT_TARGET"
  else
    echo "  ✗ $name → $archs${missing:+ (eksik:$missing)}${bad_target:+ (yanlış hedef:$bad_target)}"
    fail=1
  fi
done
if [ "$fail" -ne 0 ]; then
  echo "HATA: bir kitaplık beklenen mimari veya hedefte değil." >&2
  exit 1
fi

echo
echo "Kopyalanan statik bağımlılıklar:"
ls -1 "$VENDOR/lib/"*.a | sed 's|.*/|  |'
