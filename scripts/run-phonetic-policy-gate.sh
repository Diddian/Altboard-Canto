#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
blood_bin="${BLOOD_BIN:-blood}"
if ! command -v "$blood_bin" >/dev/null 2>&1; then
  echo "Blood v0.0.28 not available. Install a verified compiler and set BLOOD_BIN; this release gate has not passed." >&2
  exit 2
fi
version="$("$blood_bin" --version)"
[[ "$version" == 'blood 0.0.28 '* ]] || { echo "Unexpected Blood toolchain: $version" >&2; exit 2; }
printf '%s\n' "$version"
cd "$root/phonetic-policy-blood"
"$blood_bin" test --offline --engine vm
python3 "$root/verify-host-trace-blood.py" --blood "$blood_bin" "$@"
