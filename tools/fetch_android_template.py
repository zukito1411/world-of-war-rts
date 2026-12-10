"""Install just the requested Android member of the official Godot template archive."""

import argparse
import io
from pathlib import Path
import shutil
from urllib.request import Request, urlopen
from zipfile import ZipFile


class RangeFile(io.RawIOBase):
    """Read a seekable file from the release CDN without fetching every platform."""

    def __init__(self, url):
        self.url = url
        self.cursor = 0
        with urlopen(Request(url, method="HEAD"), timeout=45) as response:
            self.size = int(response.headers["Content-Length"])

    def seekable(self):
        return True

    def tell(self):
        return self.cursor

    def seek(self, offset, mode=io.SEEK_SET):
        origin = {io.SEEK_SET: 0, io.SEEK_CUR: self.cursor, io.SEEK_END: self.size}
        self.cursor = origin[mode] + offset
        return self.cursor

    def read(self, count=-1):
        available = self.size - self.cursor
        length = available if count < 0 else min(count, available)
        if length <= 0:
            return b""
        end = self.cursor + length - 1
        request = Request(self.url, headers={"Range": f"bytes={self.cursor}-{end}"})
        with urlopen(request, timeout=120) as response:
            if response.status != 206:
                raise OSError("The template CDN did not honor the requested byte range.")
            data = response.read()
        if len(data) != length:
            raise OSError("The template download ended early.")
        self.cursor += length
        return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--release", action="store_true")
    args = parser.parse_args()
    args.destination.mkdir(parents=True, exist_ok=True)
    url = (
        "https://godot-releases.nbg1.your-objectstorage.com/4.7.2-stable/"
        "Godot_v4.7.2-stable_export_templates.tpz"
    )
    with ZipFile(RangeFile(url)) as archive:
        for name in ("version.txt", "android_release.apk" if args.release else "android_debug.apk"):
            with archive.open("templates/" + name) as member:
                temp = args.destination / (name + ".partial")
                with temp.open("wb") as output:
                    shutil.copyfileobj(member, output, 16 * 1024 * 1024)
                temp.replace(args.destination / name)


if __name__ == "__main__":
    main()
