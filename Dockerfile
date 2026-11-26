# Multi-stage build for redup.rust.sglang-router (fork of sgl-router).
#
# The router is a standalone Rust workspace. `sglang-processor` and
# `sglang-api-types` are vendored under vendor/ so the image is self-contained
# (no dependency on the upstream sglang repo checkout at build time).
#
# Build:  docker build -f Dockerfile -t redup.rust.sglang-router:dev .
# Run:    docker run --rm -p 30000:30000 redup.rust.sglang-router:dev \
#            --host 0.0.0.0 --port 30000 --model-id deepseek-ai/DeepSeek-V4-Flash-Vision-Exp \
#            --worker-urls http://worker:80
#
# Optional request-body compression router->worker:
#   --compress-worker-bodies --compression-min-bytes 1024
# The worker must run with SGLANG_ENABLE_REQUEST_DECOMPRESSION=true and accept
# the `x-body-compressed: zstd` header (RequestDecompressionMiddleware).

ARG RUST_VERSION=1.92
ARG DEBIAN_VERSION=bookworm
ARG RUNTIME_BASE_IMAGE=debian:${DEBIAN_VERSION}-slim

######################## STAGE 1 — builder ##############################
FROM rust:${RUST_VERSION}-${DEBIAN_VERSION} AS builder

# dynamo-tokenizers pulls in pcre2-sys, whose build.rs links the SYSTEM
# libpcre2-8 whenever pkg-config finds it. Force it to compile its vendored
# PCRE2 and link statically, keeping the runtime self-contained.
ENV PCRE2_SYS_STATIC=1 PCRE2_SYS_USE_PKG_CONFIG=0

WORKDIR /build

# The `rust:${RUST_VERSION}-${DEBIAN_VERSION}` base already ships exactly the
# pinned toolchain (1.92), so `rust-toolchain.toml` is not copied in: leaving it
# in the build context would make cargo/rustup re-download that toolchain (and
# its clippy/rustfmt components) on every build. The base image's rustc/cargo
# 1.92 matches the pin.
#
# Cache layer: manifests + lockfile first, so source-only changes reuse the
# compiled dependency graph.
COPY Cargo.toml Cargo.lock ./
COPY sgl-kv-indexer/Cargo.toml sgl-kv-indexer/Cargo.toml
COPY vendor/sglang-api-types/Cargo.toml vendor/sglang-api-types/Cargo.toml
COPY vendor/sglang-processor/Cargo.toml vendor/sglang-processor/Cargo.toml

# Stub minimal sources so `cargo build` resolves the workspace targets without
# compiling real code yet (deps are unlocked separately below).
RUN mkdir -p src sgl-kv-indexer/src/bin vendor/sglang-api-types/src vendor/sglang-processor/src \
    && touch vendor/sglang-api-types/src/lib.rs vendor/sglang-processor/src/lib.rs sgl-kv-indexer/src/lib.rs src/lib.rs \
    && echo "fn main() {}" > src/main.rs \
    && echo "fn main() {}" > sgl-kv-indexer/src/bin/kv-indexer-server.rs \
    && echo "fn main() {}" > sgl-kv-indexer/src/bin/kv-indexer-bridge.rs \
    && cargo fetch --locked

# Bring in the real sources.
COPY src ./src
COPY sgl-kv-indexer/build.rs sgl-kv-indexer/build.rs
COPY sgl-kv-indexer/proto sgl-kv-indexer/proto
COPY sgl-kv-indexer/src sgl-kv-indexer/src
COPY vendor/sglang-api-types/src vendor/sglang-api-types/src
COPY vendor/sglang-processor/src vendor/sglang-processor/src

RUN touch sgl-kv-indexer/build.rs vendor/sglang-processor/src/lib.rs \
    && cargo build --release --bin sgl-router \
    && strip target/release/sgl-router

######################## STAGE 2 — runtime ##############################
FROM ${RUNTIME_BASE_IMAGE} AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        libssl3 \
        libgcc-s1 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /build/target/release/sgl-router /usr/local/bin/sgl-router

EXPOSE 30000

ENTRYPOINT ["/usr/local/bin/sgl-router"]