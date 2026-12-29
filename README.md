# llama-server

[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/heyvaldemar/llama-server-docker/badge)](https://scorecard.dev/viewer/?uri=github.com/heyvaldemar/llama-server-docker)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/17373/badge)](https://www.bestpractices.dev/projects/17373)

[llama.cpp](https://github.com/ggml-org/llama.cpp)'s `llama-server`, built for the CPU, on a distroless base, for `linux/amd64` and `linux/arm64`:

```bash
docker run --rm -p 127.0.0.1:8080:8080 -v "$PWD/models:/models:ro" \
  --read-only --cap-drop ALL --security-opt no-new-privileges \
  heyvaldemar/llama-server:latest -m /models/qwen2.5-0.5b-instruct-q4_k_m.gguf
```

It is a reference for what a supply chain for an AI runtime looks like when every claim can be checked by the person who reads it. The image has:

- **No shell, no package manager, no TLS library, no web UI, no downloader.** [distroless `cc-debian13`](docs/adr/0001-base-image.md) plus the server and a small static health check. Non-root (uid 65532). It runs with a read-only root filesystem and no capabilities.
- **Every input pinned.** llama.cpp by release tag and commit (`v1.1.0`, `17152752…`), the base images by digest, the build tools by a dated snapshot of the Debian archive, the test model by sha256. The compile step runs [with no network](docs/adr/0005-build-flags.md).
- **A keyless [cosign](https://github.com/sigstore/cosign) signature**, from this repository's GitHub Actions identity, on the index and on each architecture.
- **SBOMs in SPDX and CycloneDX**, one per architecture, attached to the image as attestations.
- **A [VEX](https://openvex.dev) (OpenVEX)** that says, finding by finding, whether it applies, with [honest statuses](docs/adr/0004-honest-vex.md).
- **[SLSA Build L3](https://slsa.dev/spec/v1.0/levels#build-l3) provenance** from [slsa-github-generator](docs/adr/0003-slsa-provenance.md), attached to the image.
- **A tested release.** Before anything is signed or named, the exact pushed digests run on a native amd64 and a native arm64 runner: the server starts, `/health` answers, and a [small Apache-2.0 model](tests/model.pins), pinned by sha256, answers a question. The build is then compared with the published `latest` and refused if something a `docker run`, a compose file or a manifest relies on is gone, such as a `llama-server` option or a CPU backend ([`scripts/contract-test.sh`](scripts/contract-test.sh)).
- **A [publishing order](docs/adr/0002-order-of-publishing.md)** in which a tag never names an image that is untested, unsigned or without provenance. Tags `1.2.3` are immutable on Docker Hub.
- **A [Monday refresh](docs/adr/0006-monday-refresh.md)**: every Monday the newest release is built again from `main` with the pins it holds now, through the same steps, and `1.0`, `1`, `latest` and `llama-<version>` follow it. The release tag is never touched.

Not affiliated with or endorsed by the llama.cpp project or ggml.org. This is a CPU image: no CUDA, ROCm, Vulkan or Metal.

## Run it

Mount a GGUF model and point `-m` at it. The server listens on `0.0.0.0:8080` inside the container; publish it on the loopback, or put it behind a proxy that does TLS and authentication.

```bash
docker run -d --name llama -p 127.0.0.1:8080:8080 \
  -v "$PWD/models:/models:ro" -v "$PWD/api-key:/run/api-key:ro" \
  --read-only --cap-drop ALL --security-opt no-new-privileges --memory 4g --pids-limit 256 \
  heyvaldemar/llama-server:latest \
  -m /models/qwen2.5-0.5b-instruct-q4_k_m.gguf --ctx-size 4096 --api-key-file /run/api-key

curl http://127.0.0.1:8080/health
```

- **An API key goes in a file** (`--api-key-file`), never on the command line, where `docker inspect` and `ps` show it. `/health` stays open for the health check.
- **The model is yours to bring.** The image cannot download one: it has no TLS and no `-hf`. The tests use [Qwen2.5-0.5B-Instruct](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF) (Apache-2.0), pinned by revision and sha256 in [`tests/model.pins`](tests/model.pins). Check a model's own licence before you use it.
- **Any flag of `llama-server`** goes after the image name. `--verbose` shows which CPU variant was loaded.
- **Debugging has no shell to open.** Use `docker logs`, or `docker run --rm -it --pid container:llama --network container:llama <a debug image>`.
- **Compose:** the `HEALTHCHECK` in the image (`/app/healthcheck`) works without `curl`.

Tags: `1.2.3` (immutable: the release, as it was built), `1.2`, `1`, `latest`, and `llama-1.1.0`, which follows the newest release built from that llama.cpp version. The four lines that move are rebuilt every Monday ([ADR 0006](docs/adr/0006-monday-refresh.md)); pin `1.2.3` or a digest for an image that never changes.

## Verify it

Everything below runs on a machine that has nothing from this repository. Install [cosign](https://docs.sigstore.dev/cosign/system_config/installation/), [slsa-verifier](https://github.com/slsa-framework/slsa-verifier#installation), [grype](https://github.com/anchore/grype#installation) and `jq`. The commands are the ones [`scripts/verify-release.sh`](scripts/verify-release.sh) runs on a fresh CI runner after every release, and a test fails if this page and the script disagree.

Name the release, and the three digests its tag points at:

```bash
IMAGE=heyvaldemar/llama-server
TAG=1.0.0
VERSION=v1.0.0
ISSUER=https://token.actions.githubusercontent.com
SOURCE=github.com/heyvaldemar/llama-server-docker
ID="https://github.com/heyvaldemar/llama-server-docker/.github/workflows/publish.yml@refs/tags/${VERSION}"
INDEX="$(docker buildx imagetools inspect "$IMAGE:$TAG" --format '{{.Manifest.Digest}}')"
AMD64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.architecture == "amd64") | .digest')"
ARM64="$(docker buildx imagetools inspect "$IMAGE:$TAG" --raw | jq -r '.manifests[] | select(.platform.architecture == "arm64") | .digest')"
```

**The signature.** It must verify as this repository's `publish.yml` on the release tag, and nothing else. (The tags that move, `1.0`, `1`, `latest` and `llama-*`, are rebuilt on Monday by `publish.yml` on `main`: for those, end `ID` in `@refs/heads/main` instead of the tag, and give `slsa-verifier` `--source-branch main` where the command below says `--source-tag`.)

```bash
cosign verify "$IMAGE:$TAG" --certificate-identity "$ID" --certificate-oidc-issuer "$ISSUER"
```

**The signature and the attestations on each architecture.** The SBOMs (`spdxjson`, `cyclonedx`) and the VEX (`openvex`) are attestations signed by the same identity:

```bash
for DIGEST in "$AMD64" "$ARM64"; do
  cosign verify "$IMAGE@$DIGEST" --certificate-identity "$ID" --certificate-oidc-issuer "$ISSUER"
  for TYPE in spdxjson cyclonedx openvex; do
    cosign verify-attestation "$IMAGE@$DIGEST" --type "$TYPE" --certificate-identity "$ID" --certificate-oidc-issuer "$ISSUER"
  done
done
cosign verify-attestation "$IMAGE@$INDEX" --type openvex --certificate-identity "$ID" --certificate-oidc-issuer "$ISSUER"
```

**The SLSA provenance.** It must tie the image to this source repository and this tag:

```bash
slsa-verifier verify-image "$IMAGE@$INDEX" --source-uri "$SOURCE" --source-tag "$VERSION"
```

**The SBOM and the VEX, and the scanner with and without the VEX.** The VEX is a file you can take out of the attestation:

```bash
cosign verify-attestation "$IMAGE@$AMD64" --type openvex --certificate-identity "$ID" --certificate-oidc-issuer "$ISSUER" | jq -r '.payload' | base64 -d | jq '.predicate' > vex.openvex.json
grype "$IMAGE@$AMD64"
grype "$IMAGE@$AMD64" --vex vex.openvex.json
```

The first `grype` lists every finding in the image, including the ones in the distroless base. The second drops those the VEX says are `not_affected`; what is left is the list a person still has to read. The same with Docker Scout:

```bash
docker scout cves "$IMAGE@$AMD64" --vex-location vex.openvex.json
```

The SBOMs are also on each [release](https://github.com/heyvaldemar/llama-server-docker/releases) as files. To read one from the registry, take `.predicate` out of the `spdxjson` or `cyclonedx` attestation the way the VEX is taken out above.

### What the VEX says, and what it does not

At the first build (2026-12-01, arm64) the scanner reported 56 findings in the image. The VEX gives 50 of them `not_affected` and the other 6 `under_investigation`. It is a statement about this image, not about Debian's packages in general:

- A `not_affected` status rests on either a **claim** the build checks on every image (for example, nothing under `/app` links OpenSSL, so the OpenSSL findings in the base do not apply) or a **source review** of one llama.cpp commit. See [ADR 0004](docs/adr/0004-honest-vex.md) and [`vex/`](vex/).
- A finding nobody has reviewed is `under_investigation`. It stays that way until somebody has, and the VEX never says better.
- A critical or high finding that a rebuild would fix stops the release.

## Build it

```bash
docker build -t llama-server .
scripts/test-server.sh llama-server
```

The second command downloads the test model (491 MB), checks its sha256, and runs the [server tests](scripts/test-server.sh). The Dockerfile cross-compiles: `--platform linux/arm64` on an amd64 machine, or the other way round, does not use emulation.

To move llama.cpp, change `LLAMA_CPP=<tag>:<commit>` in the [Dockerfile](Dockerfile). The build refuses a tag that does not name that commit, and the source reviews in `vex/decisions.json` stop counting until they are made again.

## Bugs, changes and vulnerabilities

- **A bug or a question:** open a [GitHub issue](https://github.com/heyvaldemar/llama-server-docker/issues).
- **A change:** open a [pull request](https://github.com/heyvaldemar/llama-server-docker/pulls). Every pull request runs the linters, the unit tests, the README check and the server tests on a native amd64 and a native arm64 runner before it can merge.
- **A vulnerability:** report it privately, not as an issue: see [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE) for this repository. The image contains llama.cpp (MIT) with cpp-httplib, nlohmann/json and rotate-bits (MIT) compiled into it; their texts are in `/licenses`. The other bundled sources it compiles, miniaudio, stb_image, subprocess.h and a SHA-256, are offered by their authors as public domain. The runtime is Debian's glibc and libstdc++, from the distroless base.

**Maintained by [Vladimir Mikhalev](https://github.com/heyvaldemar)** · Docker Captain · CNCF Ambassador · IBM Champion · AWS Community Builder
