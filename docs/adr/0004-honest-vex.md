# 0004. VEX: honest statuses, and claims that are checked

Status: accepted, 2026-12-01

## Context

A scanner reports a vulnerability for every package that carries it. In a
distroless image most of those are in code nothing runs: OpenSSL is in the
base, and `llama-server` is built without it. A list of 56 findings with no
reading is noise to a CISO, and "not affected" written without a check is
worse than the noise.

## Decision

The image's findings are published as an OpenVEX document, attached to the
index and to each architecture as a cosign attestation, and attached to the
GitHub release. It is written by `scripts/make-vex.py` from the scanner's
report (grype) and `vex/decisions.json`.

- A finding nobody reviewed is `under_investigation`. It is never given a
  better status than a decision says.
- `not_affected` needs a justification from the OpenVEX list and an impact
  statement. `affected` needs an action statement.
- A decision rests on one of two things:
  - a **claim** (`vex/claims.json`): a check over every ELF file in the image
    (`scripts/elf-facts.py`): what it links, what it imports, what text it
    carries. Example: nothing under `/app` links or names OpenSSL. The claim
    is evaluated on every image, and one that no longer holds stops the
    release. The sentence cannot go stale.
  - a **source review** of one llama.cpp commit. It names the commit, and
    stops counting when the commit changes.
- A finding of critical or high severity that has a fix, and no decision,
  stops the release: a rebuild removes it.
- The product of a statement is the image digest, as an OCI purl; the
  subcomponent is the package, as the scanner names it.

Debian's own status for these findings (no fix, minor issue, postponed) is
context, not a decision: the VEX says whether this image is affected.

## Consequences

- A review costs time and a finding stays `under_investigation` until it gets
  one. The README says how many there are: that number is the honest one.
- grype reports a finding against every binary package built from the same
  source package. The statements for `libgcc-s1`, `libgomp1` and `gcc-14-base`
  say `component_not_present`: the advisory is about libstdc++, which those
  packages do not contain.
- A source review is a person's reading. The claims are the stronger half;
  adding a claim for a source review is always an improvement.
