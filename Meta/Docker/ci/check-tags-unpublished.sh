#!/usr/bin/env bash

# Fails when any of the given tags of an image in the GitHub Container Registry is already published.
# Usage: check-tags-unpublished.sh ghcr.io/<owner>/<image> <tag>...

set -euo pipefail

image="$1"
shift
if [[ "${image}" != ghcr.io/* ]]; then
    echo "${image} is not in the GitHub Container Registry." >&2
    exit 1
fi
repository="${image#ghcr.io/}"

token="$(curl --fail --silent --show-error --retry 3 "https://ghcr.io/token?scope=repository:${repository}:pull" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])')"

for tag in "$@"; do
    status="$(curl --silent --output /dev/null --write-out '%{http_code}' --retry 3 --head \
        --header "Authorization: Bearer ${token}" \
        --header 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json' \
        --header 'Accept: application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json' \
        "https://ghcr.io/v2/${repository}/manifests/${tag}")"
    case "${status}" in
        404) ;;
        200)
            echo "${image}:${tag} is already published. Change Meta/Docker/ci/VERSION to publish another image." >&2
            exit 1
            ;;
        *)
            echo "Could not tell whether ${image}:${tag} is published (HTTP ${status})." >&2
            exit 1
            ;;
    esac
done
