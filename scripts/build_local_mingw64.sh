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
if ! command -v ruby >/dev/null 2>&1; then
  echo "*** ERROR: ruby not on PATH (install mingw-w64-x86_64-ruby)" >&2
  exit 1
fi
echo "==> Ruby: $(ruby -v)"

echo "==> Building (log: $LOG)"
set +e
./build.sh \
  -build build-release \
  -bin bin-release \
  -ruby ruby \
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
  tcl86.dll tk86.dll \
  x64-msvcrt-ruby340.dll
do
  # libexpat: IHP PyCells import xml → pyexpat (DLL load failed without it next to exe)
  # x64-msvcrt-ruby340.dll: IHP DRC/LVS Ruby tech macros
  copy_runtime "/mingw64/bin/$dll" "$INSTALL_DIR/$dll"
done

# Portable Ruby stdlib + load paths (same idea as klayout-src/scripts/deploy-win-mingw.sh).
ruby_meta="$(mktemp)"
cat >"$ruby_meta" <<'RUBY_META'
require "rbconfig"
c = RbConfig::CONFIG
puts c["ruby_version"]
puts c["arch"]
RUBY_META
RUBY_VER="$(ruby "$ruby_meta" | sed -n '1p')"
RUBY_ARCH="$(ruby "$ruby_meta" | sed -n '2p')"
rm -f "$ruby_meta"
if [[ -n "$RUBY_VER" && -d "/mingw64/lib/ruby/$RUBY_VER" ]]; then
  mkdir -p "$INSTALL_DIR/lib/ruby/$RUBY_VER"
  # Copy versioned stdlib + arch dir used by require "yaml" etc.
  rsync -a --delete "/mingw64/lib/ruby/$RUBY_VER/" "$INSTALL_DIR/lib/ruby/$RUBY_VER/" 2>/dev/null \
    || cp -a "/mingw64/lib/ruby/$RUBY_VER/." "$INSTALL_DIR/lib/ruby/$RUBY_VER/"
  {
    echo "# Builds the Ruby paths."
    echo "# KLayout will load the paths listed in this file into \$:"
    echo "# Use KLayout EXPRESSIONS syntax to specify a list of file paths."
    echo "["
    echo "  combine(inst_path, 'lib/ruby/$RUBY_VER'),"
    echo "  combine(inst_path, 'lib/ruby/$RUBY_VER/${RUBY_ARCH:-x64-mingw32}')"
    echo "]"
  } >"$INSTALL_DIR/.ruby-paths.txt"
  echo "==> Packaged Ruby $RUBY_VER ($RUBY_ARCH) stdlib + .ruby-paths.txt"
else
  echo "*** WARNING: could not package Ruby stdlib (RUBY_VER='$RUBY_VER')" >&2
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
