#!/usr/bin/env bash
# Downloads the test model into <dir> and refuses it unless its sha256 is the
# one pinned in tests/model.pins. The file is kept if it is already there and
# checks out; a file that does not check out is removed, never used.
#
#   scripts/fetch-model.sh <dir>        prints the path of the verified file
set -euo pipefail

dir="${1:?usage: fetch-model.sh <dir>}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "$root/tests/model.pins"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

mkdir -p "$dir"
file="$dir/$MODEL_FILE"

if [ -f "$file" ] && [ "$(sha256_of "$file")" = "$MODEL_SHA256" ]; then
  echo "$file"
  exit 0
fi
rm -f "$file" "$file.partial"

url="https://huggingface.co/${MODEL_REPO}/resolve/${MODEL_REVISION}/${MODEL_FILE}"
curl -fsSL --retry 5 --retry-delay 10 --retry-all-errors --max-time 900 -o "$file.partial" "$url" >&2

got="$(sha256_of "$file.partial")"
if [ "$got" != "$MODEL_SHA256" ]; then
  rm -f "$file.partial"
  echo "::error::${MODEL_FILE} has sha256 ${got}, pinned ${MODEL_SHA256}" >&2
  exit 1
fi
mv "$file.partial" "$file"
echo "$file"
