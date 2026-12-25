"""Compress the MIT HarpScore sound library without altering installed files."""
import argparse
import hashlib
from io import BytesIO
import json
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

REVIEWED = "5a99b3c033218030b0e5953f2d187730283db84ab5154567b9b4bd38f7f3e35f"
PREFIX = "HarpScore/Sounds/"


def build(installer, bank, output):
    with open(bank, "rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != REVIEWED:
            raise ValueError("Expected the MIT v1 sound library archive")
    payload = BytesIO()
    hashes = {}
    with ZipFile(bank) as sounds, ZipFile(payload, "w", ZIP_DEFLATED) as packed:
        for item in sounds.infolist():
            if item.is_dir() or not item.filename.startswith(PREFIX):
                continue
            name = item.filename[len(PREFIX):]
            if not name.endswith((".sf2", ".bin")):
                packed.writestr(name, sounds.read(item))
                continue
            # Treat arbitrary even-length data as signed words. The sample rate
            # is only a container parameter. Never resample the instrument.
            data = sounds.read(item)
            hashes[name] = hashlib.sha256(data).hexdigest()
            encoded = subprocess.run([
                "flac", "-8", "-s", "--no-padding", "--force-raw-format",
                "--endian=little", "--sign=signed", "--channels=1", "--bps=16",
                "--sample-rate=44100", "--input-size=" + str(len(data)), "-c", "-"
            ], input=data, stdout=subprocess.PIPE, check=True).stdout
            packed.writestr(name + ".flac", encoded, ZIP_STORED)
        packed.writestr("hashes.json", json.dumps(hashes))
    with ZipFile(installer) as base, ZipFile(output, "x", ZIP_DEFLATED) as out:
        for item in base.infolist():
            if not item.filename.startswith(PREFIX):
                out.writestr(item, base.read(item))
        out.writestr(PREFIX + "HarpScore.hsbank", payload.getvalue(), ZIP_STORED)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("installer", "bank", "output"):
        parser.add_argument(arg)
    build(**vars(parser.parse_args()))
