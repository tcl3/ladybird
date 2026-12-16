#!/usr/bin/env bash

# Installs the releases of CMake and Ninja that release builds on macOS and Windows use, after checking their SHA-256.
# Usage: install-build-tools.sh <macOS|Windows> <directory>

set -euo pipefail

cmake_version=4.5.1
ninja_version=1.13.2

case "$1" in
    macOS)
        cmake_name="cmake-${cmake_version}-macos-universal"
        cmake_archive="${cmake_name}.tar.gz"
        cmake_sha256=e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d
        cmake_bin="${cmake_name}/CMake.app/Contents/bin"
        ninja_archive=ninja-mac.zip
        ninja_sha256=c99048673aa765960a99cf10c6ddb9f1fad506099ff0a0e137ad8960a88f321b
        ;;
    Windows)
        cmake_name="cmake-${cmake_version}-windows-x86_64"
        cmake_archive="${cmake_name}.zip"
        cmake_sha256=bfe6eadb245dc8213e0d3feea316b520cb2aae92f5667ffd76059ba6b05c430c
        cmake_bin="${cmake_name}/bin"
        ninja_archive=ninja-win.zip
        ninja_sha256=07fc8261b42b20e71d1720b39068c2e14ffcee6396b76fb7a795fb460b78dc65
        ;;
    *)
        echo "There are no pinned build tools for $1." >&2
        exit 1
        ;;
esac

directory="$2"
mkdir -p "${directory}/ninja"

download() {
    local url="$1" sha256="$2" file="$3"
    curl --fail --silent --show-error --location --retry 5 --retry-all-errors --output "${file}" "${url}"
    actual="$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' \
        "${file}" | tr -d '\r')"
    if [[ "${actual}" != "${sha256}" ]]; then
        echo "${url} has SHA-256 ${actual}, not ${sha256}." >&2
        exit 1
    fi
}

download "https://github.com/Kitware/CMake/releases/download/v${cmake_version}/${cmake_archive}" "${cmake_sha256}" \
    "${directory}/${cmake_archive}"
if [[ "${cmake_archive}" == *.zip ]]; then
    unzip -q -o "${directory}/${cmake_archive}" -d "${directory}"
else
    tar -xzf "${directory}/${cmake_archive}" -C "${directory}"
fi

download "https://github.com/ninja-build/ninja/releases/download/v${ninja_version}/${ninja_archive}" "${ninja_sha256}" \
    "${directory}/${ninja_archive}"
unzip -q -o "${directory}/${ninja_archive}" -d "${directory}/ninja"

rm "${directory}/${cmake_archive}" "${directory}/${ninja_archive}"

if [[ -n "${GITHUB_PATH:-}" ]]; then
    {
        echo "${directory}/${cmake_bin}"
        echo "${directory}/ninja"
    } >> "${GITHUB_PATH}"
fi
echo "${directory}/${cmake_bin}"
echo "${directory}/ninja"
