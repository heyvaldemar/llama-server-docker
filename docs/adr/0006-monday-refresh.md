# 0006. The Monday refresh: the lines move, the release does not

Status: accepted, 2026-12-08

## Context

ADR 0002 makes a release the only thing that publishes. That keeps `1.2.3`
immutable and every tag signed, and it leaves a gap: the pins on `main` move
without a release (the base image's digest is refreshed by a commit, as on
2026-12-07, and a fixed package arrives in it), and until somebody cuts a release
`latest`, `1.0` and `1` keep naming the image built before. Every other image
of this fleet is rebuilt on Monday. This one was the exception.

## Decision

`publish.yml` runs on a schedule (Monday, after Pin Freshness) and by hand with
`registry=refresh`, from `main` only. It builds the newest release again with the
pins `main` holds now and runs the same steps in the same order as a release
(ADR 0002): both architectures pushed by digest, tested on native runners, signed,
SBOMs and VEX attached, SLSA provenance, a gate, and only then the names.

The names are the lines that follow the newest release: `1.0`, `1`, `latest` and
`llama-<llama.cpp version>`. **The release tag `1.2.3` is never named by a
refresh**, and Docker Hub's immutable-tag rule would refuse it if it were.

A refresh is signed by `publish.yml` on `main` (`@refs/heads/main`); a release is
signed by `publish.yml` on its tag (`@refs/tags/v1.2.3`). The README gives both.

## Consequences

- A user who pins `1.2.3` (or its digest) gets exactly the release, forever. A
  user who follows `1.0`, `1` or `latest` gets the Monday rebuild.
- The refresh's version in the SBOM file names and the image label is
  `<release>-refresh.<date>`, so a document never says it is the release.
- `main` is what a refresh publishes, so `main` is expected to be releasable at all times, as it is for the fleet's other images.
- A critical or high finding that a rebuild would fix still stops the run, as it
  stops a release: the tags stay where they were.
- The refresh adds no release and no release asset: those belong to a release. It
  does sync the Docker Hub description from the README, as a release does.
