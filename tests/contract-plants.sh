#!/usr/bin/env bash
# scripts/contract-test.sh, shown each break it exists for.
#
#   tests/contract-plants.sh
#
# The published image compared with itself has to pass. Then, for each rule,
# an image derived from it with one thing broken (or, for the options, a
# changed copy of its --help) has to fail and say what is gone. Needs Docker
# and the registry.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test="$root/scripts/contract-test.sh"
published=heyvaldemar/llama-server:latest
# A plant that removes a file borrows rm and ln from the build base the
# Dockerfile pins: the published image has no shell and no tools.
tools="$(sed -n 's/^FROM .* \(debian:[^ ]*@sha256:[0-9a-f]\{64\}\) AS build$/\1/p' "$root/Dockerfile")"
[ -n "$tools" ] || { echo "FAIL: the Dockerfile's build base was not found"; exit 1; }

work="$(mktemp -d)"
image="llama-server:contract-plant"
trap 'docker image rm -f "$image" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
mkdir "$work/context"
echo planted > "$work/context/note"
: > "$work/none.tsv"
export CONTRACT_REMOVED="$work/none.tsv"

failed=0
# expect pass|fail <what> <text the output must hold> <command...>
expect() {
  local want="$1" what="$2" text="$3" got=pass
  shift 3
  "$@" > "$work/out" 2>&1 || got=fail
  if [ "$got" = "$want" ] && grep -F -- "$text" "$work/out" >/dev/null; then
    echo "ok   $what"
  else
    echo "FAIL $what: expected ${want} with '${text}', got ${got}:"
    tail -n 20 "$work/out"
    failed=1
  fi
}

# derive <Dockerfile line...>: the published image with these lines on top.
derive() {
  printf '%s\n' "FROM $published" "$@" | docker build -q -t "$image" -f - "$work/context" >/dev/null
}

# broken <what> <text> <Dockerfile line...>: the derived image must fail.
broken() {
  local what="$1" text="$2"
  shift 2
  derive "$@"
  expect fail "$what" "$text" "$test" "$image"
}

# rm or ln, run inside the image as root.
as_root() { # as_root <tool> <args in JSON>
  printf 'USER 0\nRUN --mount=type=bind,from=%s,source=/usr/bin/%s,target=/tool ["/tool",%s]\nUSER 65532:65532' "$tools" "$1" "$2"
}

expect pass "the published image keeps its own contract" "The contract holds" "$test" "$published"

broken "another user" "gone: user:65532:65532 (this build has 0:0)" "USER 0:0"
broken "another working directory" "gone: workdir:/app" "WORKDIR /tmp"
broken "another entrypoint" 'gone: entrypoint:["/app/llama-server"]' 'ENTRYPOINT ["/app/healthcheck"]'
broken "a command where there was none" "gone: cmd:null" 'CMD ["--verbose"]'
broken "no healthcheck" "gone: healthcheck:" "HEALTHCHECK NONE"
broken "another stop signal" "gone: stopsignal:null" "STOPSIGNAL SIGINT"
broken "a volume where there was none" "gone: volumes:null" "VOLUME /models"
broken "a variable with another value" "gone: env:LLAMA_ARG_PORT=8080" "ENV LLAMA_ARG_PORT=9000"
broken "a file where the model directory is mounted" "gone: mount:/models" "COPY note /models"
broken "a file of the image's under the model directory" "gone: mount:/models" "COPY note /models/note"
broken "a directory where the API key file is mounted" "gone: mount:/run/api-key" "COPY note /run/api-key/note"

"$test" --list "$published" > "$work/list"
cpu="$(sed -n 's/^library://p' "$work/list" | grep '^/app/libggml-cpu-' | head -n 1)"
[ -n "$cpu" ] || { echo "FAIL: no CPU backend in the published image to remove"; exit 1; }
broken "a CPU backend left out" "gone: library:${cpu}" "$(as_root rm "\"${cpu}\"")"
broken "a CPU backend that is a link to nothing" "gone: library:${cpu}" "$(as_root ln "\"-sf\",\"nowhere\",\"${cpu}\"")"
broken "no healthcheck program" "gone: program:/app/healthcheck" "$(as_root rm '"/app/healthcheck"')"

# No instruction takes a port away, so this one is compared the other way
# round: the derived image is the published one, and it exposed one port more.
derive "EXPOSE 9090"
expect fail "a port no longer exposed" "gone: port:9090/tcp" "$test" --local-baseline "$published" "$image"

# A removal that is listed with its reason passes; without a reason it does not.
derive "USER 0:0"
printf 'user:65532:65532\ta reason\n' > "$work/listed.tsv"
expect pass "a listed removal" "listed removal: user:65532:65532" env CONTRACT_REMOVED="$work/listed.tsv" "$test" "$image"
printf 'user:65532:65532\n' > "$work/listed.tsv"
expect fail "a listed removal with no reason" "no reason after a tab" env CONTRACT_REMOVED="$work/listed.tsv" "$test" "$image"

# The options, on copies of the published --help.
docker run --rm --network none "$published" --help > "$work/help"
# help_plant <what> <text> <sed expression>
help_plant() {
  sed "$3" "$work/help" > "$work/changed"
  if cmp -s "$work/help" "$work/changed"; then
    echo "FAIL $1: the line this plant changes is no longer in --help"
    failed=1
    return
  fi
  expect fail "$1" "$2" "$test" --help-texts "$work/help" "$work/changed"
}
expect pass "the same --help" "The contract holds" "$test" --help-texts "$work/help" "$work/help"
help_plant "an option gone" "gone: option:--ctx-size" '/--ctx-size N/d'
help_plant "an option listed only as removed" "gone: option:--mirostat" \
  's/^\(--mirostat N  *\).*/\1the argument has been removed./'
help_plant "a variable renamed" "gone: option-env:LLAMA_ARG_THREADS" 's/(env: LLAMA_ARG_THREADS)/(env: LLAMA_ARG_N_THREADS)/'

# A registry that does not answer is a failure, never a pass.
expect fail "a published image that cannot be pulled" "cannot pull localhost:1/llama-server:latest" \
  "$test" "$published" localhost:1/llama-server:latest

[ "$failed" = 0 ] || { echo "the contract test let a break through"; exit 1; }
echo "Every planted break is noticed."
