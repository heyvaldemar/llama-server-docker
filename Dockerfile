# syntax=docker/dockerfile:1.7

# ──────────────────────────────────────────────────────────────────────────────
# heyvaldemar/llama-server: llama.cpp's llama-server, built for the CPU on
# linux/amd64 and linux/arm64, on a distroless base. It has no shell, no package
# manager and no HTTPS client; it runs as a non-root user and needs no writable
# root filesystem. The point of the image is its supply chain: every input is
# pinned, the compile step runs with no network, and what is published is
# signed, attested and read back (README.md, docs/adr/).
#
# Not affiliated with or endorsed by the llama.cpp project or ggml.org.
# ──────────────────────────────────────────────────────────────────────────────

# ──────────────────────────────────────────────────────────────────────────────
# Stage 1: llama-server. Cloned at its release tag and refused unless the tag
# names the commit pinned here. The build tools come from the Debian archive as
# it stood on the day the base image was built (a signed snapshot, so the
# compilers are the same versions whenever the image is built again). The base
# names that day in its own sources list, so moving its digest moves the date
# too, and the packages in the base and the ones installed on top of it always
# come from the same archive. The compile itself runs with
# `--network=none`: whatever the build would download (a prebuilt web UI, a
# TLS library, a dependency) is refused, not fetched.
# The build runs on the build platform and cross-compiles when the target
# differs, so the arm64 image is not built under emulation.
# ──────────────────────────────────────────────────────────────────────────────
FROM --platform=$BUILDPLATFORM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS build

ARG TARGETARCH
# <tag>:<commit>. A tag can be moved; the commit cannot.
ARG LLAMA_CPP=v1.1.0:171527522610996f5f0acf12334e185156ca8f44

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# hadolint ignore=DL3008
RUN set -euo pipefail; \
    snapshot="$(sed -n 's|^# http://snapshot\.debian\.org/archive/debian/\([0-9]\{8\}T[0-9]\{6\}Z\)$|\1|p' /etc/apt/sources.list.d/debian.sources)"; \
    [[ "$snapshot" =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || { echo "the base image does not name one Debian snapshot in debian.sources" >&2; exit 1; }; \
    echo "Debian snapshot: ${snapshot}"; \
    rm -f /etc/apt/sources.list.d/debian.sources; \
    printf 'Types: deb\nURIs: http://snapshot.debian.org/archive/debian/%s/\nSuites: trixie trixie-updates\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n\nTypes: deb\nURIs: http://snapshot.debian.org/archive/debian-security/%s/\nSuites: trixie-security\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n' \
      "$snapshot" "$snapshot" > /etc/apt/sources.list.d/snapshot.sources; \
    printf 'Acquire::Check-Valid-Until "false";\nAcquire::Retries "5";\nAPT::Install-Recommends "false";\n' > /etc/apt/apt.conf.d/90snapshot; \
    case "$TARGETARCH" in \
      amd64) triple=x86-64-linux-gnu ;; \
      arm64) triple=aarch64-linux-gnu ;; \
      *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates cmake git ninja-build binutils "g++-${triple}" "binutils-${triple}"; \
    rm -rf /var/lib/apt/lists/*

WORKDIR /src

RUN set -euo pipefail; \
    tag="${LLAMA_CPP%%:*}"; sha="${LLAMA_CPP#*:}"; \
    git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" https://github.com/ggml-org/llama.cpp.git llama.cpp; \
    [ "$(git -C llama.cpp rev-parse HEAD)" = "$sha" ] || { echo "llama.cpp ${tag} is not commit ${sha}" >&2; exit 1; }; \
    rm -rf llama.cpp/.git

COPY healthcheck.c /src/

# The flags, and why:
# - BUILD_SHARED_LIBS + GGML_BACKEND_DL + GGML_CPU_ALL_VARIANTS: one image runs
#   on any x86-64 or arm64 CPU. The CPU backend is built once per instruction
#   set and the best one for the host is loaded at start, so the image does not
#   need AVX2 (amd64) or dot-product instructions (arm64).
# - GGML_NATIVE=OFF: nothing is tuned to the machine that builds it.
# - GGML_OPENMP=OFF: no libgomp; ggml's own thread pool is used.
# - LLAMA_BUILD_IS_DEV=OFF, LLAMA_BUILD_COMMIT: the clone has no .git, so
#   `llama-server --version` is told it is the release and which commit.
# - LLAMA_OPENSSL=OFF: no TLS library in the image. The server speaks plain
#   HTTP; put it behind a proxy that terminates TLS. It cannot download models.
# - LLAMA_USE_PREBUILT_UI=OFF, LLAMA_BUILD_UI=OFF, LLAMA_CONNECT=OFF: the build
#   would otherwise fetch a prebuilt web UI and a binary from the network.
#   This is an API server; it ships no web UI.
RUN --network=none set -euo pipefail; \
    case "$TARGETARCH" in \
      amd64) triple=x86_64-linux-gnu; proc=x86_64 ;; \
      arm64) triple=aarch64-linux-gnu; proc=aarch64 ;; \
    esac; \
    printf 'set(CMAKE_SYSTEM_NAME Linux)\nset(CMAKE_SYSTEM_PROCESSOR %s)\nset(CMAKE_C_COMPILER %s-gcc)\nset(CMAKE_CXX_COMPILER %s-g++)\n' "$proc" "$triple" "$triple" > /tmp/toolchain.cmake; \
    cmake -S llama.cpp -B build -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE=/tmp/toolchain.cmake \
      -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_SHARED_LIBS=ON \
      -DGGML_BACKEND_DL=ON \
      -DGGML_CPU_ALL_VARIANTS=ON \
      -DGGML_NATIVE=OFF \
      -DGGML_OPENMP=OFF \
      -DLLAMA_BUILD_IS_DEV=OFF \
      -DLLAMA_BUILD_COMMIT="${LLAMA_CPP#*:}" \
      -DLLAMA_OPENSSL=OFF \
      -DLLAMA_USE_PREBUILT_UI=OFF \
      -DLLAMA_BUILD_UI=OFF \
      -DLLAMA_CONNECT=OFF \
      -DLLAMA_BUILD_TESTS=OFF \
      -DLLAMA_BUILD_EXAMPLES=OFF \
      -DLLAMA_BUILD_TOOLS=ON \
      -DLLAMA_BUILD_SERVER=ON \
      -DLLAMA_BUILD_COMMON=ON; \
    cmake --build build --target llama-server; \
    "${triple}-gcc" -static -Os -Wall -Werror -o build/bin/healthcheck healthcheck.c; \
    mkdir -p /out/app /out/licenses; \
    cp build/bin/llama-server build/bin/healthcheck /out/app/; \
    cp -P build/bin/*.so* /out/app/; \
    "${triple}-strip" --strip-unneeded /out/app/*; \
    cp llama.cpp/LICENSE /out/licenses/llama.cpp-LICENSE; \
    [ "$(basename -a llama.cpp/vendor/* | LC_ALL=C sort | tr '\n' ' ')" = "CMakeLists.txt cpp-httplib hash miniaudio nlohmann sheredom stb " ] \
      || { echo "llama.cpp bundles other libraries than the ones whose licences were read: read them, then copy their texts below" >&2; exit 1; }; \
    cp -r llama.cpp/licenses /out/licenses/llama.cpp-third-party; \
    cp llama.cpp/vendor/cpp-httplib/LICENSE /out/licenses/llama.cpp-third-party/LICENSE-cpp-httplib; \
    cp llama.cpp/vendor/hash/rotate-bits/LICENSE.md /out/licenses/llama.cpp-third-party/LICENSE-rotate-bits; \
    { \
      echo "llama.cpp ${LLAMA_CPP%%:*} ${LLAMA_CPP#*:}"; \
      echo "target ${TARGETARCH}"; \
      echo "cpu backends:"; \
      for f in /out/app/libggml-cpu-*.so; do echo "  ${f##*/}"; done; \
    } > /out/licenses/BUILD-INFO.txt

# ──────────────────────────────────────────────────────────────────────────────
# Stage 2: the image. distroless/cc-debian13 carries glibc, libstdc++, libgcc,
# CA certificates and tzdata, and nothing else: no shell, no package manager.
# `nonroot` runs as uid/gid 65532. Pinned by digest.
# ──────────────────────────────────────────────────────────────────────────────
FROM gcr.io/distroless/cc-debian13:nonroot@sha256:147226966a55b5d45e282d5c504872f2b0abcc2ef2a3a7eba44f8e175f872bdd

ARG LLAMA_CPP=v1.1.0:171527522610996f5f0acf12334e185156ca8f44
ARG VERSION=dev
ARG REVISION=unknown
ARG CREATED=unknown

LABEL org.opencontainers.image.title="llama-server" \
      org.opencontainers.image.description="llama.cpp's llama-server on a distroless base: CPU, linux/amd64 and linux/arm64, non-root, no shell, signed with its SBOMs, VEX and SLSA provenance." \
      org.opencontainers.image.source="https://github.com/heyvaldemar/llama-server-docker" \
      org.opencontainers.image.url="https://github.com/heyvaldemar/llama-server-docker" \
      org.opencontainers.image.documentation="https://github.com/heyvaldemar/llama-server-docker#readme" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.vendor="Vladimir Mikhalev" \
      org.opencontainers.image.base.name="gcr.io/distroless/cc-debian13:nonroot" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.created="${CREATED}" \
      io.heyvaldemar.llama-cpp.tag="${LLAMA_CPP%%:*}" \
      io.heyvaldemar.llama-cpp.commit="${LLAMA_CPP#*:}"

COPY --from=build /out/app/ /app/
COPY --from=build /out/licenses/ /licenses/

# The shared libraries sit beside the binary, and so do the CPU backends the
# server loads at start.
ENV LD_LIBRARY_PATH=/app \
    LLAMA_ARG_HOST=0.0.0.0 \
    LLAMA_ARG_PORT=8080

EXPOSE 8080
USER 65532:65532
WORKDIR /app

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 CMD ["/app/healthcheck"]

# Exec form only: there is no shell to run anything else. The model is a file
# you mount (-m /models/<file>.gguf); see README.md.
ENTRYPOINT ["/app/llama-server"]
