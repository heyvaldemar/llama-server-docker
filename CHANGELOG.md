# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

<!-- conformance: first release not before 2026-12-03 - the Docker Hub secrets for this repository are not set yet -->

### Added

- `llama-server` from llama.cpp v1.1.0 (`17152752…`) for the CPU, on `gcr.io/distroless/cc-debian13:nonroot`, for `linux/amd64` and `linux/arm64`.
- Release flow: both architectures pushed by digest, tested on native runners, signed with cosign (keyless), SBOMs (SPDX, CycloneDX) and an OpenVEX document attached as attestations, SLSA Build L3 provenance from slsa-github-generator, then named, read back from Docker Hub, and verified on a fresh runner with the README's commands.
