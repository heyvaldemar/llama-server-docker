#!/usr/bin/env bash
# Runs the image the way it is meant to run, and asks it things.
#
#   scripts/test-server.sh <image reference> [platform]
#
# <image reference> is anything `docker run` takes: a local tag, or
# heyvaldemar/llama-server@sha256:<digest> for the bytes a release is about to
# sign. [platform] is passed to `docker run --platform` (linux/amd64 or
# linux/arm64); leave it out for the engine's own.
#
# The container runs as a deployment should run it: read-only root filesystem,
# no capabilities, no new privileges, a memory and process ceiling, the model
# mounted read-only, the port published on the loopback only.
#
# What it checks:
#  1. the image: it runs as 65532, its entrypoint is llama-server, there is no
#     shell in it to run (the exec fails), and it carries the licence texts of
#     llama.cpp and of the libraries compiled into it, all of them MIT, as its
#     label says;
#  2. the server starts: /health answers 200 once the model is loaded, and the
#     image's own healthcheck program exits 0;
#  3. the CPU backend was loaded from /app, so the dynamic-backend build works
#     on this machine's CPU;
#  4. the model answers: /v1/models names it, a chat completion at temperature
#     0 returns text that names Paris, twice, identically;
#  5. an API key read from a file is enforced (401 without, 200 with) and
#     /health stays open for the healthcheck.
set -euo pipefail

image="${1:?usage: test-server.sh <image reference> [platform]}"
platform="${2:-}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
. "$root/tests/model.pins"

work="$(mktemp -d)"
name="llama-test-$$"
trap 'docker rm -f "$name" "$name-key" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

pass=0
fail=0
check() { # check <description> <command...>
  local what="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok   $what"
    pass=$((pass + 1))
  else
    echo "FAIL $what"
    fail=$((fail + 1))
  fi
}

plat=()
[ -z "$platform" ] || plat=(--platform "$platform")

model_dir="${MODEL_DIR:-$work/models}"
"$root/scripts/fetch-model.sh" "$model_dir" >/dev/null

# --- 1. the image ----------------------------------------------------------
user="$(docker image inspect --format '{{.Config.User}}' "$image")"
entry="$(docker image inspect --format '{{json .Config.Entrypoint}}' "$image")"
check "the image runs as 65532:65532" test "$user" = "65532:65532"
check "the entrypoint is /app/llama-server" test "$entry" = '["/app/llama-server"]'
check "there is no /bin/sh to run" bash -c "! docker run --rm ${plat[*]:-} --entrypoint /bin/sh '$image' -c true"
check "there is no sh on the path either" bash -c "! docker run --rm ${plat[*]:-} --entrypoint sh '$image' -c true"

made="$(docker create ${plat[@]+"${plat[@]}"} "$image")"
docker cp "$made:/licenses" "$work/licenses" >/dev/null
docker rm "$made" >/dev/null
for text in llama.cpp-LICENSE llama.cpp-third-party/LICENSE-jsonhpp llama.cpp-third-party/LICENSE-cpp-httplib llama.cpp-third-party/LICENSE-rotate-bits; do
  check "/licenses/${text} is an MIT licence" grep -qF "Permission is hereby granted, free of charge" "$work/licenses/$text"
done
check "the image's licence label says MIT" test "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.licenses"}}' "$image")" = MIT

# --- 2. the server starts --------------------------------------------------
port="${TEST_PORT:-18080}"
common=(--read-only --cap-drop ALL --security-opt no-new-privileges --memory 2g --pids-limit 256
  -v "$model_dir:/models:ro")

docker run -d --name "$name" ${plat[@]+"${plat[@]}"} "${common[@]}" -p "127.0.0.1:${port}:8080" \
  "$image" -m "/models/${MODEL_FILE}" --ctx-size 2048 --threads 2 --alias test-model --verbose >/dev/null

ready=false
for _ in $(seq 1 90); do
  if [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${port}/health" || true)" = 200 ]; then
    ready=true
    break
  fi
  [ "$(docker inspect --format '{{.State.Running}}' "$name")" = true ] || break
  sleep 2
done
if [ "$ready" != true ]; then
  echo "FAIL /health never answered 200; the container's log:"
  docker logs "$name" 2>&1 | tail -n 40
  exit 1
fi
echo "ok   /health answers 200 with the model loaded"
pass=$((pass + 1))

check "the container's root filesystem is read-only" test "$(docker inspect --format '{{.HostConfig.ReadonlyRootfs}}' "$name")" = true
check "the image's healthcheck program exits 0" docker exec "$name" /app/healthcheck
# `docker top` runs ps on the host; Docker Desktop's VM cannot answer it.
if tops="$(docker top "$name" -eo uid 2>&1)"; then
  check "the server process runs as uid 65532" grep -qx '65532' <<<"$tops"
else
  echo "skip the process uid check: docker top is not available on this engine"
fi

# --- 3. the CPU backend -----------------------------------------------------
logs="$(docker logs "$name" 2>&1)"
check "a CPU backend was loaded from /app" grep -Eq 'loaded CPU backend from /app/libggml-cpu-' <<<"$logs"

# --- 4. the model answers ---------------------------------------------------
base="http://127.0.0.1:${port}"
check "/v1/models names the model" bash -c "curl -fsS '$base/v1/models' | grep -q test-model"

ask() {
  curl -fsS --max-time 120 "$base/v1/chat/completions" -H 'Content-Type: application/json' -d '{
    "model": "test-model",
    "messages": [{"role": "user", "content": "What is the capital of France? Answer with one word."}],
    "temperature": 0, "seed": 1, "max_tokens": 16
  }'
}
first="$(ask)"
second="$(ask)"
text1="$(jq -r '.choices[0].message.content' <<<"$first")"
text2="$(jq -r '.choices[0].message.content' <<<"$second")"
echo "     the model said: ${text1}"
check "the answer names Paris" grep -qi paris <<<"$text1"
check "the same request gives the same answer" test "$text1" = "$text2"
check "the usage counts tokens" test "$(jq -r '.usage.completion_tokens' <<<"$first")" -gt 0

# --- 5. an API key from a file ----------------------------------------------
keyfile="$work/api-key"
openssl rand -hex 16 > "$keyfile"
chmod 644 "$keyfile"
kport=$((port + 1))
docker run -d --name "$name-key" ${plat[@]+"${plat[@]}"} "${common[@]}" -v "$keyfile:/run/api-key:ro" -p "127.0.0.1:${kport}:8080" \
  "$image" -m "/models/${MODEL_FILE}" --ctx-size 512 --threads 2 --api-key-file /run/api-key >/dev/null
for _ in $(seq 1 90); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${kport}/health" || true)" = 200 ] && break
  sleep 2
done
kbase="http://127.0.0.1:${kport}"
check "/health stays open with an API key set" test "$(curl -s -o /dev/null -w '%{http_code}' "$kbase/health")" = 200
check "a request without the key is refused (401)" test "$(curl -s -o /dev/null -w '%{http_code}' "$kbase/v1/models")" = 401
key="$(cat "$keyfile")"
check "a request with the key is accepted (200)" test "$(printf 'header = "Authorization: Bearer %s"\n' "$key" | curl -s -o /dev/null -w '%{http_code}' -K - "$kbase/v1/models")" = 200
check "the key is not on the container's command line" bash -c "! docker inspect --format '{{json .Config.Cmd}}{{json .Args}}' '$name-key' | grep -qF '$key'"

echo
echo "${pass} passed, ${fail} failed"
[ "$fail" = 0 ]
