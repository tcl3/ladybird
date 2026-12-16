# Copyright (c) 2024, pheonixfirewingz <luke.a.shore@proton.me>
# Copyright (c) 2024-2026, Tim Flynn <trflynn89@ladybird.org>
#
# SPDX-License-Identifier: BSD-2-Clause

import hashlib
import json
import pathlib
import subprocess
import sys
import time
import urllib.request

META_SOURCE_DIR = pathlib.Path(__file__).resolve().parent.parent
LADYBIRD_SOURCE_DIR = META_SOURCE_DIR.parent

sys.path.append(str(META_SOURCE_DIR))

from Utils.host_platform import HostArchitecture  # noqa: E402
from Utils.host_platform import HostSystem  # noqa: E402
from Utils.host_platform import Platform  # noqa: E402

VCPKG_WINDOWS_TOOL_SHA512 = {
    "2026-11-30": {
        "vcpkg.exe": "d67bd2bdc929f9b66a610c8ff0c97b0703d6a10aa221999eadea5ff73e92822877c4643a421183497dcc45d7927327f7d62cbae93194ab32f5705107b04714d4",
        "vcpkg-arm64.exe": "295cbacb665f1699b1d71dbba7073e46b50ed935b028643327667469bffc5e476e47d291a952948c841a31f045089b89b8cce9f91f77561a7459e31f3445c095",
    },
}


def file_sha512(path: pathlib.Path) -> str:
    digest = hashlib.sha512()
    with open(path, "rb") as file:
        for chunk in iter(lambda: file.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def install_windows_vcpkg_tool(vcpkg_checkout: pathlib.Path, platform: Platform):
    executable = "vcpkg-arm64.exe" if platform.host_architecture == HostArchitecture.AArch64 else "vcpkg.exe"

    metadata = (vcpkg_checkout / "scripts" / "vcpkg-tool-metadata.txt").read_text()
    release = dict(line.split("=", 1) for line in metadata.splitlines() if "=" in line)["VCPKG_TOOL_RELEASE_TAG"]
    expected_sha512 = VCPKG_WINDOWS_TOOL_SHA512.get(release, {}).get(executable)
    if expected_sha512 is None:
        sys.exit(
            f"No SHA-512 of {executable} of vcpkg-tool {release}; add it to VCPKG_WINDOWS_TOOL_SHA512 in {__file__}."
        )

    tool = vcpkg_checkout / "vcpkg.exe"
    if not tool.is_file() or file_sha512(tool) != expected_sha512:
        url = f"https://github.com/microsoft/vcpkg-tool/releases/download/{release}/{executable}"
        download = tool.with_name("vcpkg.exe.download")
        max_attempts = 3
        for attempt in range(1, max_attempts + 1):
            try:
                urllib.request.urlretrieve(url, download)
                break
            except OSError as error:
                if attempt == max_attempts:
                    raise
                delay_seconds = 15 * attempt
                print(f"Downloading {url} failed ({error}); retrying in {delay_seconds}s", file=sys.stderr)
                time.sleep(delay_seconds)
        actual_sha512 = file_sha512(download)
        if actual_sha512 != expected_sha512:
            download.unlink()
            sys.exit(f"{url} has SHA-512 {actual_sha512}, not {expected_sha512}.")
        download.replace(tool)

    (vcpkg_checkout / "vcpkg.disable-metrics").write_text("")
    subprocess.check_call(args=[tool, "version", "--disable-metrics"], cwd=vcpkg_checkout)


def build_vcpkg(vcpkg_checkout: pathlib.Path):
    platform = Platform()

    with open(LADYBIRD_SOURCE_DIR / "vcpkg.json", "r") as vcpkg_json_file:
        vcpkg_json = json.load(vcpkg_json_file)

    git_repo = "https://github.com/microsoft/vcpkg.git"
    git_rev = vcpkg_json["builtin-baseline"]

    build_dir = vcpkg_checkout.parent
    build_dir.mkdir(parents=True, exist_ok=True)

    if not vcpkg_checkout.is_dir():
        subprocess.check_call(args=["git", "clone", git_repo, vcpkg_checkout], cwd=build_dir)
    else:
        bootstrapped_vcpkg_version = (
            subprocess.check_output(["git", "-C", vcpkg_checkout, "rev-parse", "HEAD"]).strip().decode()
        )

        if bootstrapped_vcpkg_version == git_rev:
            if platform.host_system == HostSystem.Windows:
                install_windows_vcpkg_tool(vcpkg_checkout, platform)
            return

    print(f"Building vcpkg@{git_rev}")

    subprocess.check_call(args=["git", "fetch", "origin"], cwd=vcpkg_checkout)
    subprocess.check_call(args=["git", "checkout", git_rev], cwd=vcpkg_checkout)

    if platform.host_system == HostSystem.Windows:
        install_windows_vcpkg_tool(vcpkg_checkout, platform)
        return

    arguments = [vcpkg_checkout / "bootstrap-vcpkg.sh", "-disableMetrics"]

    if platform.libc_name() == "musl":
        arguments.append("-musl")

    max_attempts = 3
    for attempt in range(1, max_attempts + 1):
        try:
            subprocess.check_call(args=arguments, cwd=vcpkg_checkout)
            return
        except subprocess.CalledProcessError:
            if attempt == max_attempts:
                raise
            delay_seconds = 15 * attempt
            print(
                f"vcpkg bootstrap failed (attempt {attempt}); retrying in {delay_seconds}s",
                file=sys.stderr,
            )
            time.sleep(delay_seconds)
