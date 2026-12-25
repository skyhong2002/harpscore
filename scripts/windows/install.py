"""Install the self-contained Windows x64 release for the current user."""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
from contextlib import contextmanager
from uuid import uuid4

ROOT = Path(__file__).resolve().parent
LOCAL = Path(os.environ["LOCALAPPDATA"])


@contextmanager
def staging(parent):
    # Inherit the destination ACL. Python 3.13 TemporaryDirectory uses mode
    # 0700, which can leave files accessible only to an elevated owner.
    tmp = parent / (".harpscore-" + uuid4().hex)
    tmp.mkdir(mode=0o755)
    try:
        yield tmp
    finally:
        shutil.rmtree(tmp)


def install():
    path = ctypes.create_unicode_buffer(260)
    if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, path):
        raise OSError("Documents folder unavailable")
    docs = Path(path.value) / "MuseScore4"
    plugins = docs / "Plugins/harpscore"
    vst = LOCAL / "Programs/Common/VST3"
    config = LOCAL / "MuseScore/MuseScore4/extensions/config.json"
    entries = json.loads(config.read_text(encoding="utf-8-sig")) if config.exists() else []
    known = {entry["uri"] for entry in entries}
    for qml in (ROOT / "harpscore").glob("*.qml"):
        uri = "musescore://extensions/v1/harpscore/" + qml.name.lower()
        if uri not in known:
            entries.append({"uri": uri, "actions": [{"code": "main", "exec_point": "manually"}]})
    sounds = ROOT / "Sounds"
    for src in sounds.rglob("*.flac"):
        dst = src.with_suffix("")
        subprocess.run([ROOT / "decode.exe", src, dst], check=True)
        if hashlib.file_digest(dst.open("rb"), "sha256").hexdigest() != src.with_suffix(".sha256").read_text():
            raise ValueError("HarpScore sample checksum mismatch")
        src.with_suffix(".sha256").unlink()
        src.unlink()
    # Match MuseScore 4.7 --register-audio-plugin output even when Studio
    # lives outside Program Files. Preserve existing paths and disabled entries.
    registry = config.parent.parent / "known_audio_plugins.json"
    records = json.loads(registry.read_text(encoding="utf-8-sig")) if registry.exists() else []
    ids = {record.get("meta", {}).get("id") for record in records}
    for bundle in sounds.glob("*.vst3"):
        dest = vst / bundle.name
        if not dest.exists():
            vst.mkdir(parents=True, exist_ok=True)
            with staging(vst) as tmp:
                staged = Path(tmp) / bundle.name
                shutil.copytree(bundle, staged)
                staged.rename(dest)
        binary = Path("Contents/x86_64-win") / bundle.name
        if bundle.stem not in ids and (dest / binary).read_bytes() == (bundle / binary).read_bytes():
            records.append({
                "enabled": True, "path": dest.as_posix(),
                "meta": {"attributes": {"categories": "Instrument|Sampler"},
                         "hasNativeEditorSupport": True, "id": bundle.stem,
                         "type": "VstPlugin", "vendor": "HarpScore"},
            })
    font = docs / "SoundFonts"
    font.mkdir(parents=True, exist_ok=True)
    for src in sounds.iterdir():
        if src.is_file() and not (font / src.name).exists():
            shutil.copy2(src, font)
    shutil.copytree(ROOT / "harpscore", plugins, dirs_exist_ok=True)
    for path, data in [(registry, records), (config, entries)]:
        path.parent.mkdir(parents=True, exist_ok=True)
        with staging(path.parent) as tmp:
            staged = Path(tmp) / path.name
            staged.write_text(json.dumps(data, indent=2), encoding="utf-8")
            staged.replace(path)


if __name__ == "__main__":
    install()
