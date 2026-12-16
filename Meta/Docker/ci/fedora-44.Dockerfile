FROM fedora:44@sha256:15da97ed9aa94dd3d92c3925eb89520f6c80e07ea7ee24cba848d1f8b6912b3e

LABEL org.opencontainers.image.description="Ladybird Fedora 44 release build image"

ENV RUSTUP_HOME=/opt/rustup
ENV CARGO_HOME=/opt/cargo
ENV PATH=/opt/cargo/bin:$PATH

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

COPY Dockerfile /tmp/ladybird/Meta/Docker/ci/Dockerfile
COPY install-build-dependencies.sh /tmp/ladybird/Meta/Docker/ci/install-build-dependencies.sh
COPY rust-toolchain.toml /tmp/ladybird/rust-toolchain.toml

RUN /tmp/ladybird/Meta/Docker/ci/install-build-dependencies.sh \
    && dnf clean all \
    && rm -rf /opt/rustup/downloads /opt/rustup/tmp /opt/cargo/registry /tmp/ladybird
