#!/usr/bin/env bash
# After deploy-win-mingw.sh, copy Ruby 3.1 UCRT runtime from RubyInstaller into the
# portable target. deploy only pulls paths under /ucrt64, so RI's ruby is skipped.
set -euo pipefail

TARGET="${1:?klayout install dir (bin-release-win64-ucrt*)}"
ROOT="${RUBY31_ROOT:?set by ci_setup_windows_ruby31.sh}"

test -d "$TARGET"
test -d "$ROOT"

DLL=""
for cand in x64-ucrt-ruby310.dll x64-msvcrt-ruby310.dll; do
  if [[ -f "$ROOT/bin/$cand" ]]; then
    DLL="$cand"
    break
  fi
done
test -n "$DLL"
cp -f "$ROOT/bin/$DLL" "$TARGET/$DLL"
# Drop any MSYS2 Ruby 3.4 DLL that may have been pulled in via objdump deps.
rm -f "$TARGET"/x64-*-ruby340.dll

if [[ -d "$ROOT/lib/ruby/3.1.0" ]]; then
  mkdir -p "$TARGET/lib/ruby"
  rm -rf "$TARGET/lib/ruby/3.1.0"
  cp -a "$ROOT/lib/ruby/3.1.0" "$TARGET/lib/ruby/3.1.0"
fi

# Official Windows builds leave this empty; relative load from the DLL works.
{
  echo "# Builds the Ruby paths."
  echo "# KLayout will load the paths listed in this file into \$:"
  echo "# Use KLayout EXPRESSIONS syntax to specify a list of file paths."
  echo "["
  echo "]"
} >"$TARGET/.ruby-paths.txt"

echo "==> Bundled $DLL + lib/ruby/3.1.0 into $TARGET"
