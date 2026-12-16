#!/usr/bin/env bash

# Publishes a multi-architecture image for each image that the CI image workflow built, from the digests that its build
# jobs pushed. The version tag goes last, so that its presence means that the image's other tags were published too.
# Usage: publish-images.sh <image name> <version> <commit> <images, as JSON> <directory of the digests>

set -euo pipefail
shopt -s inherit_errexit

image_name="$1"
version="$2"
commit="$3"
images="$4"
digests="$5"

children() {
    python3 -c 'import json, sys; [print(manifest["digest"]) for manifest in json.load(sys.stdin)["manifests"]]'
}

listing="$(python3 -c 'import json, sys; [print(image["name"], image["tag_suffix"]) for image in json.loads(sys.argv[1])]' \
    "${images}")"
if [[ -z "${listing}" ]]; then
    echo "There are no images to publish." >&2
    exit 1
fi

while read -r name tag_suffix; do
    sources=()
    for arch_suffix in amd64 arm64; do
        digest="$(cat "${digests}/${name}-${arch_suffix}")"
        if ! [[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
            echo "Invalid ${name} ${arch_suffix} image digest: ${digest}" >&2
            exit 1
        fi
        sources+=("${image_name}@${digest}")
    done

    tag="${version}${tag_suffix}"
    status=0
    "$(dirname "$0")/check-tags-unpublished.sh" "${image_name}" "${tag}" 2> /dev/null || status=$?
    if [[ "${status}" -eq 1 ]]; then
        expected="$(for source in "${sources[@]}"; do docker buildx imagetools inspect --raw "${source}" | children; done | sort)"
        published="$(docker buildx imagetools inspect --raw "${image_name}:${tag}" | children | sort)"
        if [[ "${published}" == "${expected}" ]]; then
            echo "${image_name}:${tag} already lists the images of this run."
            continue
        fi
        echo "${image_name}:${tag} is already published with other images." >&2
        echo "Change Meta/Docker/ci/VERSION to publish another image." >&2
        exit 1
    elif [[ "${status}" -ne 0 ]]; then
        echo "Could not tell whether ${image_name}:${tag} is published." >&2
        exit 1
    fi

    aliases=(--tag "${image_name}:sha-${commit}${tag_suffix}")
    # An earlier attempt of an older run must not move latest back from a newer version.
    if [[ -z "${tag_suffix}" ]]; then
        latest_status=0
        "$(dirname "$0")/check-tags-unpublished.sh" "${image_name}" latest 2> /dev/null || latest_status=$?
        if [[ "${latest_status}" -eq 0 ]]; then
            aliases+=(--tag "${image_name}:latest")
        elif [[ "${latest_status}" -eq 1 ]]; then
            latest_version="$(docker buildx imagetools inspect "${image_name}:latest" --format '{{json .Image}}' \
                | python3 -c 'import json, sys; images = json.load(sys.stdin); images = images.values() if "config" not in images else [images]; print(next(iter(images))["config"]["Labels"]["org.opencontainers.image.version"])')"
            if ! [[ "${latest_version}" =~ ^[0-9]{4}\.[0-9]{2}\.[0-9]+(\.[0-9]+)?$ ]]; then
                echo "Could not tell the version of ${image_name}:latest: ${latest_version}" >&2
                exit 1
            fi
            if [[ "$(printf '%s\n' "${latest_version}" "${version}" | sort -V | tail -n 1)" == "${version}" ]]; then
                aliases+=(--tag "${image_name}:latest")
            else
                echo "${image_name}:latest stays at the newer version ${latest_version}."
            fi
        else
            echo "Could not tell whether ${image_name}:latest is published." >&2
            exit 1
        fi
    fi
    docker buildx imagetools create "${aliases[@]}" "${sources[@]}"
    docker buildx imagetools create --tag "${image_name}:${tag}" "${sources[@]}"
done <<< "${listing}"
