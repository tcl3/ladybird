#!/usr/bin/env python3
#
# Copyright (c) 2026-present, the Ladybird developers.
#
# SPDX-License-Identifier: BSD-2-Clause

import argparse
import hashlib
import os
import subprocess
import sys
import venv

from pathlib import Path
from typing import BinaryIO

LADYBIRD_SOURCE_DIR = Path(__file__).resolve().parent.parent.parent

REQUIREMENTS = LADYBIRD_SOURCE_DIR / "requirements.txt"
CACHE_ROOT = LADYBIRD_SOURCE_DIR / "Build" / "venv"


def lock_environment(lock_file: BinaryIO) -> None:
    if os.name == "nt":
        import errno
        import msvcrt
        import time

        lock_file.write(b"\0")
        lock_file.flush()
        lock_file.seek(0)

        while True:
            try:
                msvcrt.locking(lock_file.fileno(), msvcrt.LK_NBLCK, 1)
                return
            except OSError as error:
                if error.errno != errno.EACCES:
                    raise
                time.sleep(0.1)
    else:
        import fcntl

        fcntl.flock(lock_file, fcntl.LOCK_EX)


def environment_path(requirements: bytes, cache_root: Path, locked: bool = False) -> Path:
    # Use the base interpreter so running this script from the managed environment selects the same environment as
    # running it from the system Python.
    interpreter = os.path.realpath(getattr(sys, "_base_executable", sys.executable))
    identity = b"\0".join((requirements, sys.version.encode(), os.fsencode(interpreter), os.fsencode(cache_root)))
    if locked:
        identity += b"\0locked"
    return cache_root / hashlib.sha256(identity).hexdigest()[:16]


def prepare_environment(
    requirements_path: Path = REQUIREMENTS, cache_root: Path = CACHE_ROOT, locked: bool = False
) -> Path:
    requirements = requirements_path.read_bytes()
    if locked and not all(
        b"--hash=" in requirement
        for requirement in requirements.replace(b"\\\n", b" ").splitlines()
        if requirement.strip() and not requirement.lstrip().startswith(b"#")
    ):
        raise SystemExit(f"{requirements_path} is not a lock: every requirement in it needs its hashes.")
    environment = environment_path(requirements, cache_root, locked)

    binaries = environment / ("Scripts" if os.name == "nt" else "bin")
    python = binaries / ("python.exe" if os.name == "nt" else "python")

    ready = environment / ".ready"
    if ready.is_file() and python.is_file():
        return binaries

    cache_root.mkdir(parents=True, exist_ok=True)
    with (cache_root / f"{environment.name}.lock").open("a+b") as lock_file:
        lock_environment(lock_file)

        if not ready.is_file() or not python.is_file():
            venv.EnvBuilder(with_pip=True, clear=True).create(environment)

            # Install the exact snapshot used for the cache key, even if the checkout changes while pip is running.
            snapshot = environment / "requirements.txt"
            snapshot.write_bytes(requirements)

            subprocess.run(
                [
                    str(python),
                    "-m",
                    "pip",
                    "install",
                    "--quiet",
                    "--quiet",
                    "--disable-pip-version-check",
                    "--require-virtualenv",
                    "--requirement",
                    str(snapshot),
                    *(["--require-hashes", "--only-binary=:all:"] if locked else []),
                ],
                check=True,
                stdout=sys.stderr,
            )

            ready.touch()

    return binaries


def main() -> None:
    parser = argparse.ArgumentParser(description="Prepare the shared Python environment for tests and linters.")
    parser.add_argument(
        "--requirements",
        type=Path,
        default=REQUIREMENTS,
        help="The requirements to install, by default those of the linters and tools. Builds and tests use "
        "Meta/Utils/test-requirements.txt.",
    )
    parser.add_argument(
        "--locked",
        action="store_true",
        help="Require hashes for every requirement, and install only wheels, as CI does",
    )
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--print-python", action="store_true", help="Print the interpreter path without preparing it")
    output.add_argument("--print-bin", action="store_true", help="Print the binary directory after preparing it")
    args = parser.parse_args()

    if args.print_python:
        environment = environment_path(args.requirements.read_bytes(), CACHE_ROOT, args.locked)
        binaries = environment / ("Scripts" if os.name == "nt" else "bin")
        print((binaries / ("python.exe" if os.name == "nt" else "python")).as_posix())
    else:
        binaries = prepare_environment(args.requirements, locked=args.locked)
        if args.print_bin:
            print(binaries.as_posix())


if __name__ == "__main__":
    main()
