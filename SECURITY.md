# Security Policy

## Supported versions

The newest release is supported. Older releases are not rebuilt: their tags are immutable, and a fix ships as a new release. The tags that follow the newest release (`1.0`, `1`, `latest`, `llama-*`) are rebuilt every Monday from `main`.

## Reporting a vulnerability

Report privately through GitHub: [**Security → Report a vulnerability**](https://github.com/heyvaldemar/llama-server-docker/security/advisories/new) on this repository (private vulnerability reporting is enabled). Email to connect@valdemar.ai also works. The process is described at [heyvaldemar.com/security](https://heyvaldemar.com/security/).

You can expect an acknowledgment within 7 days. This project does not operate a bounty program; researchers who submit valid, responsibly disclosed reports receive public credit in the release notes and the changelog.

A flaw in llama.cpp itself belongs upstream at [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp/security); tell this repository too, so the VEX can say whether the image is affected.

Please do not open public GitHub issues for security reports.

## What is signed, and how to check it

Every release image is signed with cosign using Sigstore keyless OIDC issued to this repository's `publish.yml`, carries SBOMs and a VEX as attestations, and has SLSA Build L3 provenance. The README's [Verify it](README.md#verify-it) section has the commands. A signature that does not verify as `publish.yml` on a release tag of this repository (or, for the tags rebuilt on Monday, on `main`) is not from this project.
