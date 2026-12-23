#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Reproducible offline build for ark_cone_tc.bpf.o + static musl ark-coned (< 150 KB, BTF=n compatible)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "[1/3] Compiling ARK Cone eBPF TCX dataplane (clang -O2 -g -target bpf -mcpu=v3)..."
docker run --rm \
  -v ark-kernel-work-vol:/work_ro:ro \
  -v "${ROOT_DIR}":/src \
  ark-lab-builder:local bash -lc '
    set -euo pipefail
    UAPI="/work_ro/openwrt-v25.12.7/staging_dir/toolchain-aarch64_generic_gcc-14.3.0_musl/include"
    BPF_INC="/work_ro/openwrt-v25.12.7/staging_dir/target-aarch64_generic_musl/usr/include"
    clang -O2 -g -target bpf -mcpu=v3 -D__TARGET_ARCH_arm64 -D__BPF__ \
      -Wall -Wextra -Werror \
      -I"${UAPI}" -I"${BPF_INC}" -I/src/bpf \
      -c /src/bpf/ark_cone_tc.bpf.c \
      -o /src/bpf/ark_cone_tc.bpf.o

    # Slim stripped copy embedded via include_bytes! inside ark-coned (100% BTF=n compatible)
    llvm-objcopy \
      --strip-debug \
      --remove-section=.BTF \
      --remove-section=.BTF.ext \
      --remove-section=.llvm_addrsig \
      /src/bpf/ark_cone_tc.bpf.o \
      /src/bpf/ark_cone_tc.slim.bpf.o

    echo "[2/3] Compiling static Rust controller ark-coned (aarch64-unknown-linux-musl)..."
    cd /src/rust/ark-coned
    RUSTFLAGS="-D warnings -C link-arg=-Wl,--gc-sections" \
    CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=aarch64-linux-gnu-gcc \
      cargo build --release --target aarch64-unknown-linux-musl

    mkdir -p /src/build
    cp -f target/aarch64-unknown-linux-musl/release/ark-coned /src/build/ark-coned
    cp -f /src/bpf/ark_cone_tc.bpf.o /src/build/ark_cone_tc.bpf.o
    cp -f /src/bpf/ark_cone_tc.slim.bpf.o /src/build/ark_cone_tc.slim.bpf.o

    echo "[3/3] Verifying artifact gates..."
    ls -lh /src/bpf/ark_cone_tc.bpf.o /src/bpf/ark_cone_tc.slim.bpf.o /src/build/ark-coned
    file /src/bpf/ark_cone_tc.slim.bpf.o /src/build/ark-coned
    SLIM_BYTES=$(stat -c "%s" /src/bpf/ark_cone_tc.slim.bpf.o)
    BIN_BYTES=$(stat -c "%s" /src/build/ark-coned)
    if [ "${SLIM_BYTES}" -ge 20480 ]; then
      echo "ERROR: ark_cone_tc.slim.bpf.o exceeds 20 KB ceiling (${SLIM_BYTES} >= 20480)!" >&2
      exit 1
    fi
    if [ "${BIN_BYTES}" -ge 153600 ]; then
      echo "ERROR: ark-coned exceeds 150 KB ceiling (${BIN_BYTES} >= 153600)!" >&2
      exit 1
    fi
    echo "GATE PASS: ark_cone_tc.slim.bpf.o=${SLIM_BYTES}B (<20KB), ark-coned=${BIN_BYTES}B (<150KB)"
  '
