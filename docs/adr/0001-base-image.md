# 0001. The base image: distroless, not Docker Hardened Images

Status: accepted, 2026-12-01

## Context

The image runs one program, `llama-server`, which is C++ and links glibc,
libstdc++ and libgcc. The goal is the smallest runtime that has no shell, no
package manager and runs as a non-root user, and that anybody can rebuild.

## Decision

The final stage is `gcr.io/distroless/cc-debian13:nonroot`, pinned by the
digest of its index. It has glibc, libstdc++, libgcc, CA certificates and
tzdata, no shell and no package manager, and runs as uid 65532.

The compile stage is `debian:trixie-slim`, pinned by digest. Its build tools
come from `snapshot.debian.org`, a signed copy of the Debian archive on one day:
the compiler is the same version whenever the image is built again. The day is
the one the base image was built from, read from its own `debian.sources`, so
the digest is the only pin. Until 2026-12-23 the day was a second pin
(`APT_SNAPSHOT`); when the base moved to a newer `libc6` and the date did not,
apt could not install `libc6-dev` and the build failed. None of it reaches the
final image.
The two stages are both Debian 13, so the glibc and libstdc++ the binary was
linked against are the ones it runs on.

## Why not Docker Hardened Images

Docker Hardened Images are free and Apache-2.0
([Docker's announcement](https://www.docker.com/blog/docker-hardened-images-for-every-developer/)),
and are a good choice. They are pulled from `dhi.io`, and Docker's
[documentation](https://docs.docker.com/dhi/how-to/use/) says that takes
`docker login dhi.io` first. This image is a reference that a reader should be
able to rebuild with `docker build .` and no account, and the distroless
base needs none. If a later release moves to a DHI base, this is the record to
revisit: the build needs a login step, and the digest pin changes.

## Why not `scratch`, or a static build

llama.cpp loads its CPU backends with `dlopen` (ADR 0005), which needs a
dynamic loader and glibc. A static binary cannot do that.

## Consequences

- The base carries `libssl3`, `libgomp1` and the glibc locale converters, which
  `llama-server` does not use. The scanner reports findings in them. ADR 0004
  is how the repository says, finding by finding, whether they apply.
- `docker exec` has nothing to run. Debugging is `docker logs`, or an
  ephemeral debug container sharing the process namespace. The README says so.
- The base's digest is the one input that moves without a change here: Google
  republishes `:nonroot`. The pin moves by pull request, and the freshness
  workflow says when it is behind.
