"""Install the SDK packages needed to export and verify the debug APK."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

PACKAGES = (
    ("build-tools_r36.1_linux.zip", "936a0d6bd5ae3e2118a7567dddbc95ff67ed46e9", "build-tools/36.1.0"),
    ("platform-tools_r37.0.4-linux.zip", "ea47cb02c83c6194957d618fe62c3d68bccd7f38", "platform-tools"),
    ("platform-36_r02.zip", "2c1a80dd4d9f7d0e6dd336ec603d9b5c55a6f576", "platforms/android-36"),
)


def install(sdk, archive, checksum, target):
    destination = sdk / target
    if destination.is_dir():
        return
    with TemporaryDirectory(dir=sdk) as temp:
        work = Path(temp)
        package = work / archive
        subprocess.run(
            ["curl", "-fLsS", "--retry", "2", "--max-time", "150",
             "https://dl.google.com/android/repository/" + archive, "-o", str(package)],
            check=True,
        )
        with package.open("rb") as contents:
            digest = hashlib.file_digest(contents, "sha1").hexdigest()
        if digest != checksum:
            raise ValueError("Checksum mismatch in " + archive)
        extract = work / "unpacked"
        subprocess.run(["unzip", "-q", str(package), "-d", str(extract)], check=True)
        root = next(extract.iterdir())
        destination.parent.mkdir(parents=True, exist_ok=True)
        root.rename(destination)
        print("Installed", target, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = [pool.submit(install, args.destination, *package) for package in PACKAGES]
        for job in jobs:
            job.result()


if __name__ == "__main__":
    main()
