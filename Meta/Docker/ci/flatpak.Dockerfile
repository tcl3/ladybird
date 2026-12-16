FROM ghcr.io/flathub-infra/flatpak-github-actions:kde-6.10@sha256:f8bd34d995b16c9b3d328a0ba4796a74cd3c283d90d5df5195ce60ce8dcabe83

LABEL org.opencontainers.image.description="Ladybird Flatpak build image"

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Keep these commits in sync with the Flatpak jobs of .github/workflows/build-release.yml. Building this image needs the
# LLVM commits to still be on Flathub. If Flathub drops one, move the pins to commits that
# `flatpak remote-info --log flathub <ref>` lists.
ARG TARGETARCH
RUN case "${TARGETARCH}" in \
        amd64) \
            arch=x86_64 \
            sdk_commit=58a3c36a9e2cbd3fb3507d88d9195b3dcb8e8cde7bce86a0a0a5700a28a0ea18 \
            platform_commit=31742ff0f905913c512ea732960bbdeffa8306dcbebca45eeee62bfed0ca03a3 \
            llvm_commit=c9e20c56f83fd9b8852f85e4d14637cdab790ddb3769538c988c52bceb82f7da \
            ;; \
        arm64) \
            arch=aarch64 \
            sdk_commit=b8a093f898ca4113c1766708646bfc5d42267b776a16cbb2191c21415f99280e \
            platform_commit=cb026317831ec841a6b0f6d9808805891bad06fbac5b16d14546a7ce7a0ef1bb \
            llvm_commit=58c444e3c536ceb9176c11ddfaef9ff1feb3ac4f4f6d003ad974e5cc4aabec50 \
            ;; \
        *) \
            echo "The Flatpak build image is not available for ${TARGETARCH}." >&2 \
            && exit 1 \
            ;; \
    esac \
    && flatpak install --system --noninteractive --arch="${arch}" flathub org.freedesktop.Sdk.Extension.llvm22//25.08 \
    && flatpak update --system --noninteractive --arch="${arch}" --commit="${llvm_commit}" \
        org.freedesktop.Sdk.Extension.llvm22//25.08 \
    && mkdir -p /usr/share/ladybird \
    && for pin in "org.kde.Sdk//6.10 ${sdk_commit}" "org.kde.Platform//6.10 ${platform_commit}" \
            "org.freedesktop.Sdk.Extension.llvm22//25.08 ${llvm_commit}"; do \
        read -r ref commit <<< "${pin}" \
        && if [[ "$(flatpak info --system --arch="${arch}" --show-commit "${ref}")" != "${commit}" ]]; then \
            echo "${ref} is not at commit ${commit}." >&2 \
            && exit 1; \
        fi \
        && echo "${ref} ${arch} ${commit}" >> /usr/share/ladybird/flatpak-commits; \
    done
