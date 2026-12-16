#!/usr/bin/env bash
# Install Ruby 3.1.x for Windows KLayout CI (UCRT).
#
# MSYS2's current mingw/ucrt ruby is 3.4.x and SEGV's in RubyInterpreter init
# with this KLayout tree. Official KLayout Windows ships Ruby 3.1; match that.
#
# Usage (MSYS2 UCRT64 shell):
#   eval "$(bash scripts/ci_setup_windows_ruby31.sh)"
# Exports RUBY31_ROOT and prepends bin to PATH; prints -ruby/-rb* args for build.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="${RUBY31_CACHE:-$ROOT/.cache/ruby31}"
RI_VER="${RUBY31_VERSION:-3.1.6-1}"
RI_DIR="$CACHE/rubyinstaller-${RI_VER}-x64"
RI_7Z="$CACHE/rubyinstaller-${RI_VER}-x64.7z"
URL="${RUBY31_URL:-https://github.com/oneclick/rubyinstaller2/releases/download/RubyInstaller-${RI_VER}/rubyinstaller-${RI_VER}-x64.7z}"

mkdir -p "$CACHE"

if [[ ! -x "$RI_DIR/bin/ruby.exe" ]]; then
  if [[ ! -f "$RI_7Z" ]]; then
    echo "==> Downloading RubyInstaller ${RI_VER} (UCRT Ruby 3.1)" >&2
    curl -L --http1.1 -o "$RI_7Z" "$URL"
  fi
  echo "==> Extracting $RI_7Z" >&2
  rm -rf "$CACHE/rubyinstaller-${RI_VER}-x64" "$CACHE/_ri_extract"
  mkdir -p "$CACHE/_ri_extract"
  if command -v 7z >/dev/null 2>&1; then
    7z x -y "-o$CACHE/_ri_extract" "$RI_7Z" >/dev/null
  else
    # bsdtar can read 7z on some setups; fall back to pacman p7zip.
    pacman -S --noconfirm p7zip >/dev/null 2>&1 || true
    7z x -y "-o$CACHE/_ri_extract" "$RI_7Z" >/dev/null
  fi
  # Archive contains a single top-level folder.
  top="$(find "$CACHE/_ri_extract" -mindepth 1 -maxdepth 1 -type d | head -n1)"
  mv "$top" "$RI_DIR"
  rm -rf "$CACHE/_ri_extract"
fi

RUBY_BIN="$RI_DIR/bin/ruby.exe"
test -x "$RUBY_BIN"
echo "==> $($RUBY_BIN -v)" >&2

HDR="$("$RUBY_BIN" -rrbconfig -e "print RbConfig::CONFIG['rubyhdrdir']")"
ARCHHDR="$("$RUBY_BIN" -rrbconfig -e "print RbConfig::CONFIG['rubyarchhdrdir']")"
LIBDIR="$("$RUBY_BIN" -rrbconfig -e "print RbConfig::CONFIG['libdir']")"
LIBRUBY="$("$RUBY_BIN" -rrbconfig -e "print RbConfig::CONFIG['LIBRUBY']")"
LIBFILE="$LIBDIR/$LIBRUBY"
test -f "$HDR/ruby.h"
test -f "$ARCHHDR/ruby/config.h"
test -f "$LIBFILE"

VERCODE="$("$RUBY_BIN" -rrbconfig -e "puts (RbConfig::CONFIG['MAJOR'] || 0).to_i*10000+(RbConfig::CONFIG['MINOR'] || 0).to_i*100+(RbConfig::CONFIG['TEENY'] || 0).to_i")"

# Emit shell exports for the caller (eval).
cat <<EOF
export RUBY31_ROOT=$(printf '%q' "$RI_DIR")
export PATH=$(printf '%q' "$RI_DIR/bin"):\$PATH
# Prefer this Ruby over MSYS2 ruby 3.4 on PATH.
export KLAYOUT_RUBY_ARGS="-ruby $(printf '%q' "$RUBY_BIN") -rbinc $(printf '%q' "$HDR") -rbinc2 $(printf '%q' "$ARCHHDR") -rblib $(printf '%q' "$LIBFILE") -rbvers $(printf '%q' "$VERCODE")"
EOF
