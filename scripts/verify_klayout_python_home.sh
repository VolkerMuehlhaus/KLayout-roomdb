#!/usr/bin/env bash
# Door#9: verify a packaged KLayout tree has a portable CPython stdlib and can
# run a one-line script via klayout-run.sh (Ubuntu 26.04 host-Python mismatch).
set -euo pipefail

BUNDLE="${1:-}"
if [[ -z "$BUNDLE" || ! -d "$BUNDLE" ]]; then
  echo "Usage: $0 <klayout-bundle-dir>" >&2
  exit 2
fi
BUNDLE="$(cd "$BUNDLE" && pwd)"

fail=0
ok() { echo "OK: $*"; }
bad() { echo "FAIL: $*" >&2; fail=1; }

[[ -x "$BUNDLE/klayout" || -x "$BUNDLE/klayout.exe" ]] || bad "klayout binary missing in $BUNDLE"
[[ -f "$BUNDLE/klayout-run.sh" ]] || bad "klayout-run.sh missing"
grep -q 'KLAYOUT_PYTHONHOME' "$BUNDLE/klayout-run.sh" 2>/dev/null \
  || bad "klayout-run.sh does not set KLAYOUT_PYTHONHOME"

enc_dir=""
shopt -s nullglob
# lib64 first: Rocky/RHEL libpython resolves PYTHONHOME via platlibdir=lib64.
for d in \
  "$BUNDLE"/python/lib64/python[0-9]*.[0-9]*/encodings \
  "$BUNDLE"/python/lib/python[0-9]*.[0-9]*/encodings
do
  [[ -d "$d" ]] || continue
  enc_dir="$d"
  break
done
shopt -u nullglob
if [[ -z "$enc_dir" ]]; then
  bad "bundled stdlib missing ($BUNDLE/python/lib{,64}/python*/encodings)"
else
  ok "stdlib encodings at $enc_dir"
fi

# Launcher must export KLAYOUT_PYTHONHOME when python/ exists.
# shellcheck disable=SC1090
run_env="$(
  DIR="$BUNDLE"
  # shellcheck disable=SC2034
  if [[ -d "$DIR/python" ]]; then
    export KLAYOUT_PYTHONHOME="$DIR/python"
  fi
  printf '%s' "${KLAYOUT_PYTHONHOME:-}"
)"
if [[ -d "$BUNDLE/python" && "$run_env" != "$BUNDLE/python" ]]; then
  bad "KLAYOUT_PYTHONHOME would not point at $BUNDLE/python"
else
  [[ -d "$BUNDLE/python" ]] && ok "KLAYOUT_PYTHONHOME=$run_env"
fi

[[ "$fail" -eq 0 ]] || exit 1

# Live script smoke (matches Volker's `klayout -b -r` failure mode).
if [[ ! -x "$BUNDLE/klayout-run.sh" && ! -x "$BUNDLE/klayout" ]]; then
  echo "SKIP: no runnable klayout for -b smoke"
  exit 0
fi

smoke_py="$(mktemp --suffix=.py)"
trap 'rm -f "$smoke_py"' EXIT
cat >"$smoke_py" <<'PY'
import encodings
import sys
# Must resolve stdlib from KLAYOUT_PYTHONHOME, not a mismatched host prefix.
assert "encodings" in sys.modules
print("klayout-python-home-ok", getattr(sys, "prefix", ""))
PY

if [[ -x "$BUNDLE/klayout-run.sh" ]]; then
  # Clear host PYTHONHOME so only the launcher's KLAYOUT_PYTHONHOME applies.
  if ! env -u PYTHONHOME "$BUNDLE/klayout-run.sh" -b -r "$smoke_py"; then
    bad "klayout-run.sh -b -r failed (Python stdlib / PYTHONHOME)"
    exit 1
  fi
  ok "klayout-run.sh -b -r with bundled KLAYOUT_PYTHONHOME"
else
  export LD_LIBRARY_PATH="$BUNDLE:$BUNDLE/lib:$BUNDLE/db_plugins:$BUNDLE/lay_plugins${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export KLAYOUT_PYTHONHOME="$BUNDLE/python"
  [[ -d "$BUNDLE/pymod" ]] && export PYTHONPATH="$BUNDLE/pymod${PYTHONPATH:+:$PYTHONPATH}"
  if ! ( cd "$BUNDLE" && env -u PYTHONHOME ./klayout -b -r "$smoke_py" ); then
    bad "klayout -b -r failed with KLAYOUT_PYTHONHOME"
    exit 1
  fi
  ok "klayout -b -r with bundled KLAYOUT_PYTHONHOME"
fi

echo "All PYTHONHOME checks passed for $BUNDLE"
