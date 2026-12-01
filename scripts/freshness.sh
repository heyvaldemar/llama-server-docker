#!/usr/bin/env bash
# Says which pinned input of the Dockerfile has a newer upstream, and exits 1
# if any has. Nothing here changes a pin: a pin moves by pull request, and a
# llama.cpp move also means reviewing vex/decisions.json (ADR 0004).
#
#   scripts/freshness.sh
#
# Reads the registries with `docker buildx imagetools inspect` and the
# llama.cpp tags with `git ls-remote`, so it spends no GitHub API quota.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
late=0

check_image() { # check_image <name> <reference with tag> <pinned digest>
  local now
  now="$(docker buildx imagetools inspect "$2" --format '{{.Manifest.Digest}}')"
  if [ "$now" = "$3" ]; then
    echo "ok    $1: ${2} is still ${3:0:19}…"
  else
    echo "LATE  $1: ${2} is now ${now:0:19}…, the Dockerfile pins ${3:0:19}…"
    late=1
  fi
}

# shellcheck disable=SC2016
debian="$(sed -n 's/^FROM --platform=\$BUILDPLATFORM debian:\([a-z-]*\)@\(sha256:[0-9a-f]*\) AS build/\1 \2/p' "$root/Dockerfile")"
check_image "build base" "debian:${debian% *}" "${debian#* }"

distroless="$(sed -n 's#^FROM gcr.io/distroless/\(cc-debian13:nonroot\)@\(sha256:[0-9a-f]*\)$#\1 \2#p' "$root/Dockerfile")"
check_image "runtime base" "gcr.io/distroless/${distroless% *}" "${distroless#* }"

pin="$(sed -n 's/^ARG LLAMA_CPP=//p' "$root/Dockerfile" | head -n 1)"
newest="$(git ls-remote --tags --refs https://github.com/ggml-org/llama.cpp.git 'refs/tags/v[0-9]*' | sed 's#.*refs/tags/##' | sort -V | tail -n 1)"
if [ "$newest" = "${pin%%:*}" ]; then
  echo "ok    llama.cpp: ${newest} is the newest release tag"
else
  echo "LATE  llama.cpp: ${newest} is out, the Dockerfile pins ${pin%%:*}"
  late=1
fi
exit "$late"
