"""Install HarpScore and optional user-supplied Bamboo sounds for one macOS user."""
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
SOUNDS = ("Bamboo Plain.sf2", "Bamboo Reed156 Bass.vst3", "Bamboo Reed154 Chord.vst3")


def install(home, plugins, package=ROOT):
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
    for name in SOUNDS:
        source = package / "Sounds" / name
        if not source.exists():
            continue
        if source.suffix == ".vst3":
            if platform.machine() != "arm64":
                raise ValueError("Bamboo VST3 需要 Apple silicon / Apple silicon required")
            subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(source)], check=True)
            dest = home / "Library/Audio/Plug-Ins/VST3" / name
        else:
            with source.open("rb") as f:
                header = f.read(12)
            if header[:4] != b"RIFF" or header[8:] != b"sfbk":
                raise ValueError("Invalid SoundFont: " + name)
            dest = home / "Documents/MuseScore4/SoundFonts" / name
        if dest.exists():
            print("保留既有音源 / Kept existing:", name)
            continue
        copies.append((source, dest))
        sounds.append(name)
    notice = package / "Sounds/Bamboo-LICENSE.txt"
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
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit("安裝未完成 / Installation failed: " + str(exc))
