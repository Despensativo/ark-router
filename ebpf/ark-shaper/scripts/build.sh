#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Reproducible offline build for ark_shaper_tc.bpf.o + static musl ark-shaperd (< 400 KB)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "[1/3] Compiling eBPF TC dataplane (clang -O2 -g -target bpf -mcpu=v3)..."
docker run --rm \
  -v ark-kernel-work-vol:/work_ro:ro \
  -v "${ROOT_DIR}":/src \
  ark-lab-builder:local bash -lc '
    set -euo pipefail
    UAPI="/work_ro/openwrt-v25.12.7/staging_dir/toolchain-aarch64_generic_gcc-14.3.0_musl/include"
    BPF_INC="/work_ro/openwrt-v25.12.7/staging_dir/target-aarch64_generic_musl/usr/include"
    clang -O2 -g -target bpf -mcpu=v3 -D__TARGET_ARCH_arm64 \
      -Wall -Wextra -Werror \
      -I"${UAPI}" -I"${BPF_INC}" -I/src/bpf \
      -c /src/bpf/ark_shaper_tc.bpf.c \
      -o /src/bpf/ark_shaper_tc.bpf.o

    # Slim stripped copy embedded via include_bytes! inside ark-shaperd
    llvm-objcopy \
      --strip-debug \
      --remove-section=.BTF \
      --remove-section=.BTF.ext \
      --remove-section=.llvm_addrsig \
      /src/bpf/ark_shaper_tc.bpf.o \
      /src/bpf/ark_shaper_tc.slim.bpf.o

    echo "[2/3] Compiling static Rust controller (aarch64-unknown-linux-musl)..."
    cd /src/rust/ark-shaperd
    RUSTFLAGS="-C link-arg=-Wl,--gc-sections" \
    CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=aarch64-linux-gnu-gcc \
      cargo build --release --target aarch64-unknown-linux-musl

    mkdir -p /src/build
    cp -f target/aarch64-unknown-linux-musl/release/ark-shaperd /src/build/ark-shaperd
    cp -f /src/bpf/ark_shaper_tc.bpf.o /src/build/ark_shaper_tc.bpf.o

    echo "[2b/3] Compiling static 60Hz UDP + ICMP benchmark probe..."
    STAGING_DIR="/work_ro/openwrt-v25.12.7/staging_dir/target-aarch64_generic_musl" \
      /work_ro/openwrt-v25.12.7/staging_dir/toolchain-aarch64_generic_gcc-14.3.0_musl/bin/aarch64-openwrt-linux-musl-gcc \
      -O2 -static -pthread -s -Wall -Wextra -Werror \
      /src/scripts/udp_probe60.c -o /src/build/udp_probe60

    echo "[3/3] Verifying artifact gates..."
    ls -lh /src/bpf/ark_shaper_tc.bpf.o /src/bpf/ark_shaper_tc.slim.bpf.o /src/build/ark-shaperd
    file /src/bpf/ark_shaper_tc.bpf.o /src/build/ark-shaperd
    BIN_BYTES=$(stat -c "%s" /src/build/ark-shaperd)
    echo "ark-shaperd size: ${BIN_BYTES} bytes"
    if [ "${BIN_BYTES}" -ge 409600 ]; then
      echo "ERROR: ark-shaperd exceeds 400 KB ceiling (${BIN_BYTES} >= 409600)!" >&2
      exit 1
    fi
    echo "GATE PASS: static musl ark-shaperd < 400 KB (${BIN_BYTES} bytes)"
  '
