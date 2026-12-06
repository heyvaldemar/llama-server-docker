# 0002. The order of publishing: digest first, name last

Status: accepted, 2026-12-01

## Context

An image tag is a promise. If `latest` can name an image that was never
tested, or whose signature failed to upload, a user who verified "the tag"
verified nothing. This fleet shipped such an image twice in November 2026:
a tag run moved tags before it had signed (heyvaldemar/aws-kubectl 2.2.0), and
a Sigstore outage after the push left `latest` on an unsigned image for 37
hours. Docker Hub's immutable tags make the first of those permanent.

## Decision

A release runs these steps in this order, and a step that fails stops the
steps after it (`publish.yml`):

1. **Build.** Both architectures are pushed together by digest
   (`push-by-digest=true`), with no tag. Nothing names the image.
2. **Test.** A native amd64 runner and a native arm64 runner pull that exact
   digest and run `scripts/test-server.sh`: the server starts with a read-only
   root filesystem and no capabilities, `/health` answers, the model answers,
   an API key read from a file is enforced.
3. **Sign and attest.** cosign signs the index and each architecture,
   keyless, with the run's GitHub OIDC identity. SBOMs (SPDX and CycloneDX)
   and the VEX are attached as attestations. In parallel, the SLSA generator
   attaches the provenance (ADR 0003).
4. **Gate.** The signature is read back from the registry and verified as this
   run; `slsa-verifier` verifies the provenance for this source and tag.
5. **Name.** Only now do the tags (`1.2.3`, `1.2`, `1`, `latest`,
   `llama-<version>`) point at the digest, in one
   `imagetools create --prefer-index=false`, which copies the index as it is.
   Without that flag a new, unsigned index digest is created.
6. **Read back.** Every tag is read from Docker Hub, and the digest it names
   must carry a signature that verifies.
7. **Verify.** A fresh runner with no registry login and no secret runs
   `scripts/verify-release.sh`, whose commands are the README's.

The cosign version that signs is v2.6.6, which stores signatures as
`sha256-<digest>.sig` tags. The verify job installs the newest cosign, so a
user who installs today is the one tested.

## Release first

A release is a GitHub release (`v1.2.3`, with notes from `CHANGELOG.md`).
Publishing the image is something the release does, not the other way round:
`publish.yml` has no trigger on a push to main that publishes. The
`1.2.3` tag on Docker Hub is immutable.

## Consequences

- A run that fails between the push and the name leaves an untagged digest on
  Docker Hub. It is unreachable by any tag and harmless.
- A re-run of a release is refused at the name step by the immutable `1.2.3`
  tag. A broken release is fixed by `1.2.4`.
- A rehearsal (`workflow_dispatch`, `registry=ghcr`) runs the same jobs against
  a private GHCR repository, so a change to this order is tried without
  touching Docker Hub.
