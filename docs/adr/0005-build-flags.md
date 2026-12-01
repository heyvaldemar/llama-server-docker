# 0005. How llama.cpp is built

Status: accepted, 2026-12-01

## Decision

llama.cpp is pinned by release tag and commit (`ARG LLAMA_CPP=<tag>:<commit>`);
the build refuses a tag that names another commit. The build:

- **CPU backends as dynamic variants** (`BUILD_SHARED_LIBS`, `GGML_BACKEND_DL`,
  `GGML_CPU_ALL_VARIANTS`, `GGML_NATIVE=OFF`): the CPU backend is compiled once
  per instruction set and the best one for the host is loaded at start. One
  image runs on any x86-64 or arm64 CPU, with AVX2, AVX-512 or AMX, or with
  none of them, and nothing is tuned to the build machine. The variant
  loaded appears in the log with `--verbose`.
- **No TLS** (`LLAMA_OPENSSL=OFF`): no OpenSSL in the program. The server
  speaks plain HTTP, and TLS is the proxy's job. It also cannot download a
  model: you mount one.
- **No web UI, no prebuilt downloads** (`LLAMA_USE_PREBUILT_UI=OFF`,
  `LLAMA_BUILD_UI=OFF`, `LLAMA_CONNECT=OFF`): llama.cpp's build can fetch a
  prebuilt UI and a binary from the network. This image is an API server.
- **The compile step runs with `--network=none`.** Source and build tools are
  fetched in earlier steps, each checked (the commit; the signed archive
  snapshot). If a flag above were missed, the build would fail and not fetch.
- **OpenMP off** (`GGML_OPENMP=OFF`): ggml's own thread pool is used.
- **Cross-compiled, not emulated.** The build runs on the builder's own
  architecture and cross-compiles for the other, so the arm64 image is not
  built under QEMU. It is tested on a real arm64 runner.
- `LLAMA_BUILD_IS_DEV=OFF` and `LLAMA_BUILD_COMMIT`: the clone has no `.git`;
  `llama-server --version` says the release.

## Also in the image

`/app/healthcheck`, 60 lines of C, statically linked: the image has no shell
and no `curl`, so Docker's `HEALTHCHECK` needs a program of its own. It asks
`GET /health` on the loopback and exits 0 on a 200.
