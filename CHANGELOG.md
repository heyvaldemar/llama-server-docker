# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Security

- **`gcr.io/distroless/cc-debian13:nonroot` was rebuilt upstream**; the pin moved from `sha256:29ee70762214…` to `sha256:46bae1955087…`. Same tag, a rebuilt base: the usual shape of a security fix in a base layer. The published tags carry it once the image is rebuilt, tested and signed from this commit.
- **cosign moves from v2.6.1 to v2.6.6** in the publish workflow (`COSIGN_VERSION`), which the build, sign and publish jobs read. v2.6.6 fixes two medium advisories about the old attestation format ([GHSA-vv3j-mww7-7h5p](https://github.com/sigstore/cosign/security/advisories/GHSA-vv3j-mww7-7h5p), [GHSA-m887-h3mp-ww97](https://github.com/sigstore/cosign/security/advisories/GHSA-m887-h3mp-ww97)). Still the v2 line: signatures stay tag-based on Docker Hub.

## [1.0.0] - 2026-12-02

### Added

- `llama-server` from llama.cpp v1.1.0 (`17152752…`) for the CPU, on `gcr.io/distroless/cc-debian13:nonroot`, for `linux/amd64` and `linux/arm64`.
- Release flow: both architectures pushed by digest, tested on native runners, signed with cosign (keyless), SBOMs (SPDX, CycloneDX) and an OpenVEX document attached as attestations, SLSA Build L3 provenance from slsa-github-generator, then named, read back from Docker Hub, and verified on a fresh runner with the README's commands.
