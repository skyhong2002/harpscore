"""Install HarpScore and the optional sound library for one macOS user."""
import hashlib
import json
import struct
from zipfile import ZipFile, BadZipFile
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
SOUNDS = ("Bamboo Plain.sf2", "Bamboo Reed156 Bass.vst3", "Bamboo Reed154 Chord.vst3")


def pcm_blocks(wav):
    # afconvert writes WAVE_FORMAT_EXTENSIBLE, unsupported by Apple Python 3.9.
    # Preserve the exact bytes, then verify against the original SHA-256.
    with wav.open("rb") as stream:
        header = stream.read(12)
        if header[:4] != b"RIFF" or header[8:] != b"WAVE":
            raise ValueError("Invalid WAVE file")
        while True:
            kind, size = struct.unpack("<4sI", stream.read(8))
            if kind == b"data":
                break
            stream.seek(size + size % 2, 1)
        while size:
            block = stream.read(min(size, 1048576))
            if not block:
                raise ValueError("Incomplete audio data")
            yield block
            size -= len(block)


def unpack_library(bank, folder):
    with ZipFile(bank) as archive:
        hashes = json.loads(archive.read("hashes.json"))
        for entry in archive.namelist():
            if entry == "hashes.json":
                continue
            path = Path(entry)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("Invalid library path")
            if path.suffix != ".flac":
                target = Path(archive.extract(entry, folder))
                if path.parent.name == "MacOS":
                    target.chmod(0o755)
                continue
            target = folder / path.with_suffix("")
            target.parent.mkdir(parents=True, exist_ok=True)
            digest = hashlib.sha256()
            with tempfile.TemporaryDirectory(dir=folder) as temp:
                src, wav = Path(temp) / "data.flac", Path(temp) / "data.wav"
                with archive.open(entry) as stream, src.open("wb") as out:
                    shutil.copyfileobj(stream, out)
                subprocess.run(["/usr/bin/afconvert", str(src), "-o", str(wav),
                                "-f", "WAVE", "-d", "LEI16"], check=True)
                with target.open("wb") as out:
                    for block in pcm_blocks(wav):
                        digest.update(block)
                        out.write(block)
            if digest.hexdigest() != hashes.pop(str(path.with_suffix("")), None):
                raise ValueError("音色庫還原失敗 / Sound library checksum mismatch")
        if hashes or not all((folder / name).exists() for name in SOUNDS):
            raise ValueError("音色庫不完整 / Incomplete sound library")


def install(home, plugins, package=ROOT):
    folder = package / "Sounds"
    bank = folder / "HarpScore.hsbank"
    if not bank.exists():
        return install_files(home, plugins, package, folder)
    print("正在解壓 HarpScore 音色庫… / Unpacking HarpScore Sound Library…", flush=True)
    with tempfile.TemporaryDirectory() as temp:
        unpack_library(bank, Path(temp))
        install_files(home, plugins, package, Path(temp))


def install_files(home, plugins, package, folder):
    config = home / "Library/Application Support/MuseScore/MuseScore4/extensions/config.json"
    entries = json.loads(config.read_text()) if config.exists() else []
    known = {entry["uri"]: entry for entry in entries}
    target = plugins / "harpscore"
    copies = []
    for source in sorted((package / "harpscore").iterdir()):
        if source.suffix not in (".qml", ".py", ".js"):
            continue
        copies.append((source, target / source.name))
        if source.suffix == ".qml":
            uri = "musescore://extensions/v1/harpscore/" + source.name.lower()
            if uri not in known:
                entries.append({"uri": uri, "actions": [{"code": "main", "exec_point": "manually"}]})
    sounds = []
    for name, label in zip(SOUNDS, ("半音階 / Chromatic", "低音 / Bass", "和弦 / Chord")):
        source = folder / name
        if not source.exists():
            continue
        if source.suffix == ".vst3":
            if platform.machine() != "arm64":
                raise ValueError("HarpScore VST3 需要 Apple silicon / Apple silicon required")
            subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(source)], check=True)
            dest = home / "Library/Audio/Plug-Ins/VST3" / name
        else:
            with source.open("rb") as f:
                header = f.read(12)
            if header[:4] != b"RIFF" or header[8:] != b"sfbk":
                raise ValueError("Invalid SoundFont: " + label)
            dest = home / "Documents/MuseScore4/SoundFonts" / name
        if dest.exists():
            print("保留既有音源 / Kept existing:", label)
            continue
        copies.append((source, dest))
        sounds.append(label)
    notice = folder / "Bamboo-LICENSE.txt"
    if notice.is_file():
        copies.append((notice, home / "Documents/MuseScore4/SoundFonts/Bamboo-LICENSE.txt"))
    for source, dest in copies:
        dest.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
            staged = Path(tmp) / source.name
            if source.is_dir():
                shutil.copytree(source, staged)
            else:
                shutil.copy2(source, staged)
            staged.replace(dest)
    config.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=config.parent) as tmp:
        staged = Path(tmp) / config.name
        staged.write_text(json.dumps(entries, indent=2) + "\n")
        staged.replace(config)
    print("已安裝外掛 / Installed:", target)
    for name in sounds:
        print("已安裝音源 / Installed:", name)
    print("請開啟 MuseScore 4 → Plugins → Composing/arranging tools")


if __name__ == "__main__":
    if subprocess.run(["/usr/bin/pgrep", "-x", "-u", str(Path.home().stat().st_uid), "mscore"],
                      stdout=subprocess.DEVNULL).returncode == 0:
        sys.exit("請先儲存並結束 MuseScore，再執行安裝。 / Save and quit MuseScore, then run again.")
    pref = subprocess.run(["/usr/bin/defaults", "read", "org.musescore.MuseScore4",
                           "application.paths.myPlugins"], capture_output=True, text=True)
    home = Path.home()
    plugins = Path(pref.stdout.strip()).expanduser() if not pref.returncode else None
    try:
        install(home, plugins if plugins and plugins.is_absolute() else home / "Documents/MuseScore4/Plugins")
    except (OSError, ValueError, BadZipFile, struct.error, subprocess.CalledProcessError) as exc:
        sys.exit("安裝未完成 / Installation failed: " + str(exc))
