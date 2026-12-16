#!/usr/bin/env bash

# Prints the versions of the compilers that a PGO profile depends on, or checks them against those of a profile.
# Usage: pgo-compiler-identity.sh [--check <identity file of the profile>]

set -euo pipefail

if [[ "$(uname -s)" == "Darwin" ]]; then
    clang=(xcrun clang)
else
    clang=(clang)
fi

clang_version="$("${clang[@]}" --version | sed -n 1p)"
clang_major="$("${clang[@]}" -dumpversion | cut -d . -f 1)"
rustc_version="$(rustc --version)"
if [[ -z "${clang_version}" || ! "${clang_major}" =~ ^[0-9]+$ || -z "${rustc_version}" ]]; then
    echo "Could not tell the versions of Clang and rustc." >&2
    exit 1
fi

identity="clang: ${clang_version}
clang major: ${clang_major}
rustc: ${rustc_version}"

if [[ $# -eq 0 ]]; then
    echo "${identity}"
    exit 0
fi

if [[ $# -ne 2 || "$1" != "--check" ]]; then
    echo "Usage: $0 [--check <identity file of the profile>]" >&2
    exit 1
fi

# Apple Clang's version does not follow LLVM's, so macOS builds compare the whole Clang version.
if [[ "$(uname -s)" == "Darwin" ]]; then
    fields="clang|clang major|rustc"
else
    fields="clang major|rustc"
fi

expected="$(grep -E "^(${fields}): " "$2")"
actual="$(grep -E "^(${fields}): " <<< "${identity}")"
if [[ "${expected}" != "${actual}" ]]; then
    echo "The profile was recorded with compilers that this build does not match." >&2
    echo "Profile:" >&2
    echo "${expected}" >&2
    echo "This build:" >&2
    echo "${actual}" >&2
    exit 1
fi
echo "${actual}"
