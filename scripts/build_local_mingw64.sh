#!/usr/bin/env bash
# Local MinGW64 build of vendored KLayout + mroom.
#
# Default install: Documents/KLayout/bin-release (self-contained local portable).
# For Door Tool Manager use that path while iterating — do NOT mix a MinGW build
# into an existing CI UCRT room-stack tree (partial overwrite → Entry Point /
# gsi crashes). To refresh Door's room-stack from a local build, wipe/replace
# the whole klayout folder with this install dir, or set INSTALL_DIR to an empty
# directory and point Door LayoutTools there.
#
# CI (klayout-windows artifact) remains the release path for Help → updates.
set -euo pipefail
export PATH="/mingw64/bin:/usr/bin:${PATH:-}"
export MSYSTEM="${MSYSTEM:-MINGW64}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KLAYOUT="${KLAYOUT:-$ROOT/klayout-src}"
export COMMONDB_ROOT="${COMMONDB_ROOT:-/c/Users/anton/Documents/Room}"
export CAPNP_ROOT="${CAPNP_ROOT:-$COMMONDB_ROOT/third_party/capnp-install}"
export CAPNP_SKIP_CHECK="${CAPNP_SKIP_CHECK:-1}"
JOBS="${JOBS:-8}"
LOG="${LOG:-$ROOT/_build_klayout_local.log}"
INSTALL_DIR="${INSTALL_DIR:-/c/Users/anton/Documents/KLayout/bin-release}"

QMAKE_BIN="$(command -v qmake-qt5)"
[[ -n "$QMAKE_BIN" ]] || { echo "qmake-qt5 missing" >&2; exit 1; }

if ! command -v make >/dev/null 2>&1 && command -v mingw32-make >/dev/null 2>&1; then
  mkdir -p "$HOME/bin"
  ln -sf "$(command -v mingw32-make)" "$HOME/bin/make"
  export PATH="$HOME/bin:$PATH"
fi

sed -i 's/\r$//' "$ROOT/scripts/"*.sh "$KLAYOUT/build.sh" || true

echo "==> COMMONDB_ROOT=$COMMONDB_ROOT"
echo "==> QMAKE=$QMAKE_BIN ($("$QMAKE_BIN" -query QT_INSTALL_LIBS))"
bash "$ROOT/scripts/regenerate_klayout_capnp.sh"
bash "$ROOT/scripts/setup_klayout_mroom.sh" "$KLAYOUT"

# build.sh uses `which $0` and `readlink -f`; override readlink so PREFIX is Windows-absolute.
readlink() {
  if [[ "${1:-}" == "-f" ]]; then
    shift
    local p
    p="$(command readlink -f "$@" 2>/dev/null || realpath "$@" 2>/dev/null || echo "$@")"
    cygpath -m "$p"
    return 0
  fi
  command readlink "$@"
}
export -f readlink

cd "$KLAYOUT"
chmod +x ./build.sh ./version.sh || true

# Ruby is required for native IHP Open-PDK DRC/LVS menus (tech/macros/*.lym are Ruby).
# Pin to Ruby 3.1 msvcrt (same as official KLayout Windows). MSYS2 ruby 3.4 SEGV's
# in RubyInterpreter init with this tree.
RUBY31_PREFIX="${RUBY31_PREFIX:-/c/Users/anton/AppData/Local/Temp/ruby31-mingw/prefix}"
RUBY31_HDR="$RUBY31_PREFIX/include/ruby-3.1.0"
RUBY31_ARCHHDR="$RUBY31_PREFIX/include/ruby-3.1.0/x64-mingw32"
RUBY31_LIB="$RUBY31_PREFIX/lib/libx64-msvcrt-ruby310.dll.a"
RUBY31_DLL="$RUBY31_PREFIX/bin/x64-msvcrt-ruby310.dll"
if [[ ! -f "$RUBY31_HDR/ruby.h" || ! -f "$RUBY31_ARCHHDR/ruby/config.h" || ! -f "$RUBY31_LIB" || ! -f "$RUBY31_DLL" ]]; then
  echo "*** ERROR: Ruby 3.1 msvcrt toolchain missing under $RUBY31_PREFIX" >&2
  echo "    need ruby.h, x64-mingw32/ruby/config.h, libx64-msvcrt-ruby310.dll.a, x64-msvcrt-ruby310.dll" >&2
  exit 1
fi
# build.sh still needs a runnable ruby binary for -e probes; version/headers come from -rb*.
if ! command -v ruby >/dev/null 2>&1; then
  echo "*** ERROR: ruby not on PATH (install mingw-w64-x86_64-ruby for build probes)" >&2
  exit 1
fi
echo "==> Probe Ruby: $(ruby -v)"
echo "==> Link Ruby 3.1 msvcrt: $RUBY31_LIB (rbvers=30103)"

echo "==> Building (log: $LOG)"
set +e
./build.sh \
  -build build-release \
  -bin bin-release \
  -ruby ruby \
  -rbinc "$RUBY31_HDR" \
  -rbinc2 "$RUBY31_ARCHHDR" \
  -rblib "$RUBY31_LIB" \
  -rbvers 30103 \
  -nolibgit2 \
  -python python \
  -qmake "$QMAKE_BIN" \
  -option "-j${JOBS}" \
  2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}
set -e
echo "BUILD_EXIT=$rc"
if [[ $rc -ne 0 ]]; then
  tail -n 100 "$LOG" >&2 || true
  exit "$rc"
fi

test -x bin-release/klayout.exe
ls -la bin-release/klayout.exe
ls -la bin-release/db_plugins/mroom.dll

echo "==> Installing into $INSTALL_DIR (force-match MinGW/Qt runtime to this build)"
mkdir -p "$INSTALL_DIR/db_plugins" "$INSTALL_DIR/platforms" "$INSTALL_DIR/imageformats" "$INSTALL_DIR/iconengines"

cp -f bin-release/klayout.exe "$INSTALL_DIR/"
cp -f bin-release/*.dll "$INSTALL_DIR/" 2>/dev/null || true
cp -f bin-release/db_plugins/*.dll "$INSTALL_DIR/db_plugins/" 2>/dev/null || true

# ALWAYS overwrite toolchain/Qt runtimes from the same MinGW that built klayout.
# copy_if_absent previously left CI UCRT libstdc++ next to a mingw64 klayout_db.dll
# → "Entry Point Not Found" (_ZNSo5seekpESt4fposliE) when Door room-stack was the target.
copy_runtime() {
  local src="$1" dst="$2"
  if [[ -f "$src" ]]; then
    cp -f "$src" "$dst"
  fi
}
for dll in \
  libstdc++-6.dll libgcc_s_seh-1.dll libwinpthread-1.dll \
  Qt5Core.dll Qt5Gui.dll Qt5Widgets.dll Qt5Network.dll Qt5Xml.dll \
  Qt5PrintSupport.dll Qt5Svg.dll Qt5Multimedia.dll Qt5Sql.dll \
  Qt5Designer.dll Qt5XmlPatterns.dll Qt5UiTools.dll \
  libpython3.14.dll zlib1.dll libzstd.dll libpcre2-16-0.dll \
  libharfbuzz-0.dll libfreetype-6.dll libpng16-16.dll \
  libglib-2.0-0.dll libintl-8.dll libiconv-2.dll libdouble-conversion.dll \
  libicuin78.dll libicuuc78.dll libicudt78.dll \
  libbz2-1.dll libbrotlidec.dll libbrotlicommon.dll libgraphite2.dll \
  libmd4c.dll libpcre2-8-0.dll \
  libexpat-1.dll libffi-8.dll libsqlite3-0.dll liblzma-5.dll \
  libssl-3-x64.dll libcrypto-3-x64.dll \
  libncursesw6.dll libreadline8.dll libpanelw6.dll \
  tcl86.dll tk86.dll
do
  # libexpat: IHP PyCells import xml → pyexpat (DLL load failed without it next to exe)
  # Ruby 3.1 DLL is copied from RUBY31_PREFIX below (not MSYS2 3.4).
  copy_runtime "/mingw64/bin/$dll" "$INSTALL_DIR/$dll"
done

# Official KLayout Windows ships Ruby 3.1 msvcrt — match that runtime.
cp -f "$RUBY31_DLL" "$INSTALL_DIR/x64-msvcrt-ruby310.dll"
rm -f "$INSTALL_DIR/x64-msvcrt-ruby340.dll"
OFFICIAL_RUBY_LIB="${RUBY31_STDLIB:-/c/Users/anton/AppData/Local/Temp/kl_official_ruby/lib/ruby}"
if [[ -d "$OFFICIAL_RUBY_LIB/3.1.0" ]]; then
  mkdir -p "$INSTALL_DIR/lib/ruby"
  rsync -a --delete "$OFFICIAL_RUBY_LIB/3.1.0/" "$INSTALL_DIR/lib/ruby/3.1.0/" 2>/dev/null \
    || { rm -rf "$INSTALL_DIR/lib/ruby/3.1.0"; cp -a "$OFFICIAL_RUBY_LIB/3.1.0" "$INSTALL_DIR/lib/ruby/3.1.0"; }
  # Match upstream deploy-win-mingw: empty path list; Ruby resolves relative to the DLL.
  {
    echo "# Builds the Ruby paths."
    echo "# KLayout will load the paths listed in this file into \$:"
    echo "# Use KLayout EXPRESSIONS syntax to specify a list of file paths."
    echo "["
    echo "]"
  } >"$INSTALL_DIR/.ruby-paths.txt"
  echo "==> Packaged Ruby 3.1.0 msvcrt stdlib + empty .ruby-paths.txt"
else
  echo "*** WARNING: Ruby 3.1 stdlib missing at $OFFICIAL_RUBY_LIB/3.1.0" >&2
fi

if [[ -d /mingw64/share/qt5/plugins/platforms ]]; then
  cp -f /mingw64/share/qt5/plugins/platforms/*.dll "$INSTALL_DIR/platforms/" 2>/dev/null || true
fi
if [[ -d /mingw64/share/qt5/plugins/imageformats ]]; then
  cp -f /mingw64/share/qt5/plugins/imageformats/*.dll "$INSTALL_DIR/imageformats/" 2>/dev/null || true
fi
if [[ -d /mingw64/share/qt5/plugins/iconengines ]]; then
  cp -f /mingw64/share/qt5/plugins/iconengines/*.dll "$INSTALL_DIR/iconengines/" 2>/dev/null || true
fi
# Mark as local MinGW stack so we do not confuse with CI UCRT bundles.
{
  echo "source=local-mingw64"
  echo "built_at=$(date -Iseconds 2>/dev/null || date)"
  echo "COMMONDB_ROOT=${COMMONDB_ROOT}"
} >"$INSTALL_DIR/BUNDLE_SOURCE.txt"

test -x "$INSTALL_DIR/klayout.exe"
ls -la "$INSTALL_DIR/klayout.exe" "$INSTALL_DIR/db_plugins/mroom.dll"
echo "OK: $INSTALL_DIR/klayout.exe"
