#!/usr/bin/env bash
# Contract test: does a new build keep what the published image gave its users?
#
#   scripts/contract-test.sh <new-image> [<published-image>]
#
# <published-image> is heyvaldemar/llama-server:latest, the line a build is
# about to move. It is pulled for the new image's platform, and a pull that
# fails fails the test.
#
# scripts/test-server.sh asks whether the server works. This asks whether a
# `docker run`, a compose file or a Kubernetes manifest written for the image
# already published still does. So the new build must keep:
#
#   - the user (UID and GID), working directory, entrypoint, command,
#     healthcheck, stop signal and volumes, unchanged;
#   - every exposed port and every variable the image sets, with its value;
#   - every program in /app and every shared library, the CPU backends among
#     them: a missing CPU variant leaves some machines slow or crashing, and
#     the runner that tests the image may not be one of them;
#   - /models and /run/api-key, where the README mounts the model and the key,
#     free to be mounted on;
#   - every option `llama-server --help` lists, and every variable it reads an
#     option from: people write both into manifests, and llama.cpp renames them.
#
# A removal that is meant is listed with its reason in
# tests/contract-removed.tsv, and the release notes have to name it. That
# holds for a new major release too: nothing is skipped by version number.
#
# The rest of the arguments serve tests/contract-plants.sh, which shows this
# test each break it exists for:
#
#   --local-baseline <new> <published>   compare two local images, pull nothing
#   --help-texts <published> <new>       compare two saved --help texts only
#   --list <image>                       print what the image would be held to
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
removed="${CONTRACT_REMOVED:-$root/tests/contract-removed.tsv}"
usage="usage: contract-test.sh <new-image> [<published-image>]"

work="$(mktemp -d)"
container=""
cleanup() {
  [ -z "$container" ] || docker rm "$container" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

contract() { python3 -I "$root/scripts/contract.py" "$@"; }

# items <image> <file>: everything the image promises, into <file>.
items() {
  docker image inspect -f '{{json .Config}}' "$1" > "$work/config.json"
  contract config "$work/config.json" > "$2"

  container="$(docker create "$1")"
  docker export "$container" | contract files - >> "$2"
  docker rm "$container" >/dev/null
  container=""

  docker run --rm --network none --entrypoint /app/llama-server "$1" --help > "$work/help.txt" \
    || { echo "FAIL: /app/llama-server --help does not run in $1" >&2; exit 1; }
  contract options "$work/help.txt" >> "$2"
}

# A parser that reads nothing would hold the next build to nothing.
readable() {
  local want
  for want in '^program:/app/llama-server$' '^library:/app/libggml-cpu-' '^option:--model$' '^option-env:LLAMA_ARG_'; do
    grep -q -- "$want" "$1" || { echo "FAIL: nothing matching ${want} was read from $2: this test can no longer read the image" >&2; exit 1; }
  done
}

local_baseline=false
case "${1:-}" in
  --help-texts)
    contract options "${2:?$usage}" > "$work/published"
    contract options "${3:?$usage}" > "$work/new"
    contract compare "$work/published" "$work/new" "$removed"
    exit 0
    ;;
  --list)
    items "${2:?$usage}" "$work/new"
    cat "$work/new"
    exit 0
    ;;
  --local-baseline)
    local_baseline=true
    shift
    ;;
esac

new="${1:?$usage}"
published="${2:-heyvaldemar/llama-server:latest}"

if [ "$local_baseline" = false ]; then
  platform="$(docker image inspect -f '{{.Os}}/{{.Architecture}}' "$new")"
  docker pull -q --platform "$platform" "$published" >/dev/null \
    || { echo "FAIL: cannot pull ${published} (${platform}), so there is nothing to compare with. Nothing was checked; run again when the registry answers." >&2; exit 1; }
fi
echo "new:       $new"
echo "published: $published ($(docker image inspect -f '{{join .RepoDigests " "}}' "$published"))"

items "$published" "$work/published"
readable "$work/published" "$published"
items "$new" "$work/new"
contract compare "$work/published" "$work/new" "$removed"
