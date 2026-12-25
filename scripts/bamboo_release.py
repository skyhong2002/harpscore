"""Combine the reviewed Bamboo archive with the standard macOS installer."""
import argparse
import hashlib
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

REVIEWED = "6a1998ed58c415680440aa37b3497d50d191bb60adc958351855e8a90401d34a"
PREFIX = "HarpScore/Sounds/"


def licensed_font(data):
    # Keep the RIFF chunk sizes, null terminator, PCM and all preset offsets intact.
    start = data.index(b"ICMT") + 8
    size = int.from_bytes(data[start-4:start], "little")
    note = b"Bamboo Plain | MIT License | Copyright (c) 2026 HarpScore contributors | See Bamboo-LICENSE.txt"
    if start + size > data.index(b"sdta") or size <= len(note):
        raise ValueError("Unexpected SoundFont INFO chunk")
    return data[:start] + note.ljust(size-1) + b"\0" + data[start+size:]


def build(installer, bank, output):
    if hashlib.sha256(bank.read_bytes()).hexdigest() != REVIEWED:
        raise ValueError("Expected the reviewed Bamboo v1 input archive")
    with ZipFile(installer) as base, ZipFile(bank) as sounds, ZipFile(output, "x", ZIP_DEFLATED) as out:
        for item in base.infolist():
            if not item.filename.startswith(PREFIX):
                out.writestr(item, base.read(item))
        out.writestr(PREFIX + "Bamboo-LICENSE.txt", base.read("HarpScore/LICENSE"))
        for item in sounds.infolist():
            name = item.filename
            if item.is_dir() or not name.startswith(PREFIX + "Bamboo "):
                continue
            data = sounds.read(item)
            if name.endswith(".sf2"):
                data = licensed_font(data)
            out.writestr(item, data, compresslevel=1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("installer", "bank", "output"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    build(args.installer, args.bank, args.output)
