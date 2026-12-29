# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **A contract test.** Before a build is signed or named, `scripts/contract-test.sh` compares it, on amd64 and arm64, with the published `latest` and refuses it if something users rely on is gone or changed: the user, working directory, entrypoint, command, healthcheck, stop signal, volumes, exposed port, the image's environment variables, the programs and shared libraries (every CPU backend among them), the mount paths the README gives, and every option and option variable `llama-server --help` lists. A removal that is meant is listed with its reason in `tests/contract-removed.tsv`. Pull requests run the same test, and `tests/contract-plants.sh` shows it each break. The image is unchanged.
- **A Monday refresh.** `publish.yml` now also runs every Monday, and by hand with `registry=refresh`, from `main`: it builds the newest release again with the pins `main` holds now, runs the same steps in the same order as a release (build by digest, test on native amd64 and arm64, sign, SBOMs, VEX, SLSA provenance, gate, name) and moves `1.0`, `1`, `latest` and `llama-<version>` to it. The release tag `1.0.0` is never named by it. Until now the pins on `main` reached those tags only when somebody cut a release. A refresh is signed by `publish.yml` on `main`; the README and [ADR 0006](docs/adr/0006-monday-refresh.md) say how to verify it.

### Changed

- **The build tools' archive date follows the build base.** The Dockerfile reads the Debian snapshot date from the pinned `debian:trixie-slim` image instead of a second pin, `APT_SNAPSHOT`. The two had come apart: the refreshes of 19 and 21 December moved the base to one with a newer `libc6` than the archive of 30 November could match, `apt-get install` failed, and both were reverted. The build stops if the base names no date.
- The Docker Hub short description is one line in the style of the fleet's other images, and says the image is rebuilt weekly.

### Fixed

- **The links on the Docker Hub page work.** Docker Hub does not know this repository, so `LICENSE`, `SECURITY.md` and every other relative link of the README led to a 404 there. The publish workflow now sends them written out in full, and `tests/docker-hub-page.py` fails when a link leads nowhere or when the page would be longer than the 25,000 bytes Docker Hub keeps.
- **The licence texts of two libraries compiled into the server were missing.** llama.cpp's own `licenses` directory names only nlohmann/json. The server also contains cpp-httplib and rotate-bits, both MIT, and their texts are now in `/licenses/llama.cpp-third-party`. The label stays `MIT`: everything llama.cpp compiles in here is MIT or public domain. `scripts/test-server.sh` checks the texts and the label, and the build stops when llama.cpp bundles a library nobody has read the licence of.

### Security

- **`debian:trixie-slim`, the build base, was rebuilt upstream**; the pin moved from `sha256:8aa5a7bf5a19…` to `sha256:faa19aad47c2…`, and the build tools with it, from the archive of 30 November to the one of 18 December 2026. Neither reaches the final image, except what the compiler and the static health check take from glibc and libstdc++.
- **`gcr.io/distroless/cc-debian13:nonroot` was rebuilt upstream**; the pin moved from `sha256:46bae1955087…` to `sha256:147226966a55…`. Same tag, a rebuilt base: the usual shape of a security fix in a base layer. The published tags carry it once the image is rebuilt, tested and signed from this commit.
- **`gcr.io/distroless/cc-debian13:nonroot` was rebuilt upstream**; the pin moved from `sha256:29ee70762214…` to `sha256:46bae1955087…`. Same tag, a rebuilt base: the usual shape of a security fix in a base layer. The published tags carry it once the image is rebuilt, tested and signed from this commit.
- **cosign moves from v2.6.1 to v2.6.6** in the publish workflow (`COSIGN_VERSION`), which the build, sign and publish jobs read. v2.6.6 fixes two medium advisories about the old attestation format ([GHSA-vv3j-mww7-7h5p](https://github.com/sigstore/cosign/security/advisories/GHSA-vv3j-mww7-7h5p), [GHSA-m887-h3mp-ww97](https://github.com/sigstore/cosign/security/advisories/GHSA-m887-h3mp-ww97)). Still the v2 line: signatures stay tag-based on Docker Hub.

## [1.0.0] - 2026-12-02

### Added

- `llama-server` from llama.cpp v1.1.0 (`17152752…`) for the CPU, on `gcr.io/distroless/cc-debian13:nonroot`, for `linux/amd64` and `linux/arm64`.
- Release flow: both architectures pushed by digest, tested on native runners, signed with cosign (keyless), SBOMs (SPDX, CycloneDX) and an OpenVEX document attached as attestations, SLSA Build L3 provenance from slsa-github-generator, then named, read back from Docker Hub, and verified on a fresh runner with the README's commands.
