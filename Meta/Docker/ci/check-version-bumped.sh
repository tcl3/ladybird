#!/usr/bin/env bash

# Fails when a change to the CI images, or to how they are built and published, leaves Meta/Docker/ci/VERSION as it was.
# Usage: check-version-bumped.sh <base commit>

set -euo pipefail

base="$(git merge-base "$1" HEAD)"
changed_files="$(git diff --name-only "${base}" HEAD)"

mapfile -t image_inputs < <(grep -Ex '\.github/workflows/ci-image\.yml|Meta/Docker/ci/.*|rust-toolchain\.toml' \
    <<< "${changed_files}" | grep -vx 'Meta/Docker/ci/VERSION' || true)

image_docker_actions() {
    git show "$1:.github/workflows/actions.lock" 2> /dev/null | awk '
        /^[^ ]/ { section = $1 }
        /^    \047/ { key = $1; sub(/:$/, "", key) }
        section == "workflows:" && key == "\047.github/workflows/ci-image.yml\047" && /^        - \047docker\// {
            used[$2] = 1
            print
        }
        section == "dependencies:" && key in used { print }
    '
}
if [[ "$(image_docker_actions "${base}")" != "$(image_docker_actions HEAD)" ]]; then
    image_inputs+=(.github/workflows/actions.lock)
fi

if (( ${#image_inputs[@]} )) && ! grep -qx 'Meta/Docker/ci/VERSION' <<< "${changed_files}"; then
    echo "Meta/Docker/ci/VERSION must change when these inputs of the CI images change:" >&2
    printf '%s\n' "${image_inputs[@]}" >&2
    exit 1
fi
