#!/usr/bin/env bash

# Fails when any of the given tags of an image in the GitHub Container Registry is already published. Exits with 1
# when a tag is published, and with 2 when the registry cannot tell.
# Usage: check-tags-unpublished.sh ghcr.io/<owner>/<image> <tag>...

set -euo pipefail

image="$1"
shift
if [[ "${image}" != ghcr.io/* ]]; then
    echo "${image} is not in the GitHub Container Registry." >&2
    exit 2
fi
repository="${image#ghcr.io/}"

if ! token="$(curl --fail --silent --show-error --retry 3 "https://ghcr.io/token?scope=repository:${repository}:pull" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')"; then
    echo "Could not get a token to read ${image}." >&2
    exit 2
fi

for tag in "$@"; do
    if ! status="$(curl --silent --output /dev/null --write-out '%{http_code}' --retry 3 --head \
        --header "Authorization: Bearer ${token}" \
        --header 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json' \
        --header 'Accept: application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
        "https://ghcr.io/v2/${repository}/manifests/${tag}")"; then
        echo "Could not reach the registry to tell whether ${image}:${tag} is published." >&2
        exit 2
    fi
    case "${status}" in
        404) ;;
        200)
            echo "${image}:${tag} is already published. Change Meta/Docker/ci/VERSION to publish another image." >&2
            exit 1
            ;;
        *)
            echo "Could not tell whether ${image}:${tag} is published (HTTP ${status})." >&2
            exit 2
            ;;
    esac
done
