#!/usr/bin/env bash

# Replaces the rustup of the runner image with a fixed release, after checking its SHA-256, unless the image has that
# release, and stops rustup from updating itself.
# Usage: install-rustup.sh <macOS|Windows> <arm64|x86_64>

set -euo pipefail

rustup_version=1.29.3

case "$1-$2" in
    macOS-arm64)
        target=aarch64-apple-darwin
        file=rustup-init
        sha256=63752a1919a3a4793173ec70f8f212621a7ce38ba6a246095984482f4de20f9f
        ;;
    Windows-x86_64)
        target=x86_64-pc-windows-msvc
        file=rustup-init.exe
        sha256=38027d51d69a5d05493627a0634dbea52d6cd793c8f072d2373d3f4163eec7db
        ;;
    *)
        echo "There is no pinned rustup for $1 on $2." >&2
        exit 1
        ;;
esac

cargo_home="${CARGO_HOME:-${HOME}/.cargo}"
if command -v cygpath > /dev/null; then
    cargo_bin="$(cygpath -u "${cargo_home}")/bin"
    native_cargo_bin="$(cygpath -w "${cargo_bin}")"
else
    cargo_bin="${cargo_home}/bin"
    native_cargo_bin="${cargo_bin}"
fi
export PATH="${cargo_bin}:${PATH}"
if [[ -n "${GITHUB_PATH:-}" ]]; then
    echo "${native_cargo_bin}" >> "${GITHUB_PATH}"
fi

installed_version() {
    rustup --version 2> /dev/null | sed -n 's/^rustup \([0-9][0-9.]*\) .*/\1/p'
}

if [[ "$(installed_version)" != "${rustup_version}" ]]; then
    directory="$(mktemp -d)"
    curl --fail --silent --show-error --location --retry 5 --retry-all-errors --output "${directory}/${file}" \
        "https://static.rust-lang.org/rustup/archive/${rustup_version}/${target}/${file}"
    actual="$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' \
        "${directory}/${file}" | tr -d '\r')"
    if [[ "${actual}" != "${sha256}" ]]; then
        echo "rustup-init ${rustup_version} has SHA-256 ${actual}, not ${sha256}." >&2
        exit 1
    fi
    chmod +x "${directory}/${file}"
    "${directory}/${file}" -y --no-modify-path --default-toolchain none --profile minimal
    rm -r "${directory}"
fi

rustup set auto-self-update disable
if [[ "$(installed_version)" != "${rustup_version}" ]]; then
    echo "Expected rustup ${rustup_version}, not $(installed_version)." >&2
    exit 1
fi
echo "rustup ${rustup_version}"
