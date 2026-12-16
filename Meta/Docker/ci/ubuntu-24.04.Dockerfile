FROM ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18

LABEL org.opencontainers.image.description="Ladybird Ubuntu 24.04 release build image"

ENV DEBIAN_FRONTEND=noninteractive
ENV RUSTUP_HOME=/opt/rustup
ENV CARGO_HOME=/opt/cargo
ENV PATH=/opt/cargo/bin:$PATH

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

COPY Dockerfile /tmp/ladybird/Meta/Docker/ci/Dockerfile
COPY install-build-dependencies.sh /tmp/ladybird/Meta/Docker/ci/install-build-dependencies.sh
COPY rust-toolchain.toml /tmp/ladybird/rust-toolchain.toml

RUN /tmp/ladybird/Meta/Docker/ci/install-build-dependencies.sh \
    && rm -rf /opt/rustup/downloads /opt/rustup/tmp /opt/cargo/registry /tmp/ladybird /var/lib/apt/lists/*
