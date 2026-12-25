"""Assign HarpScore sources to a saved MuseScore 4 copy. No score XML edits."""
import json
import os
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET
from zipfile import ZipFile, ZIP_DEFLATED, BadZipFile

AUDIO = "audiosettings.json"
MANIFEST = "META-INF/container.xml"
WINDOWS = sys.platform == "win32"
BASS = "HarpScore Bass" if WINDOWS else "Bamboo Reed156 Bass"
CHORD = "HarpScore Chord" if WINDOWS else "Bamboo Reed154 Chord"
PLAIN = "HarpScore Chromatic" if WINDOWS else "Bamboo Plain"


def source(name):
    attrs = {"playbackSetupData": "last.last.last"}
    meta = {"id": name, "type": "vst_plugin", "vendor": "HarpScore" if WINDOWS else "Bamboo",
            "hasNativeEditorSupport": True, "attributes": attrs}
    if name == PLAIN:
        meta.update(id=name + r"\0\0", type="fluid_soundfont", vendor="Fluid",
                    hasNativeEditorSupport=False)
        attrs.update(presetBank="0", presetProgram="0", presetName="Soft Chromatic",
                     soundFontName=name)
    else:
        attrs["categories"] = "Instrument|Sampler"
    return {"resourceMeta": meta, "unitConfiguration": {}}


def instruments(score):
    for part in score.findall("./Score/Part"):
        inst = part.find("Instrument")
        if inst is None or not part.get("id"):
            continue
        key = inst.get("id", "")
        label = " ".join(part.findtext(p, "") or "" for p in
                         ("trackName", "Instrument/longName", "Instrument/trackName"))
        if key.startswith("bass-harmonica"):
            name = BASS
        elif key.startswith("chord-harmonica") or (
                key == "concertina" and re.search(r"\bchord\b|和弦", label, re.I)):
            name = CHORD
        elif key.startswith(("harmonica-c", "chromatic-harmonica")) or (
                key == "harmonica" and re.search(r"chromatic|半音階|C H\.", label, re.I)):
            name = PLAIN
        else:
            continue
        yield part.get("id"), key, name


def documents():
    if WINDOWS:
        import ctypes
        path = ctypes.create_unicode_buffer(260)
        if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, path) == 0:
            return Path(path.value)
    return Path.home() / "Documents"


def check_installed(names):
    home = Path.home()
    vst = [home / "Library/Audio/Plug-Ins/VST3", Path("/Library/Audio/Plug-Ins/VST3")]
    if WINDOWS:
        vst = [Path(os.environ["LOCALAPPDATA"]) / "Programs/Common/VST3",
               Path(os.environ["CommonProgramFiles"]) / "VST3"]
    missing = []
    for name in sorted(names):
        if name == PLAIN:
            if not (documents() / "MuseScore4/SoundFonts" / (name + ".sf2")).is_file():
                missing.append(name)
        elif not any((root / (name + ".vst3") / "Contents" / (("x86_64-win/" + name + ".vst3") if WINDOWS else ("MacOS/" + name))).is_file()
                     for root in vst):
            missing.append(name)
    if missing:
        raise ValueError("請先安裝音源並重開 MuseScore：" + "、".join({PLAIN: "半音階口琴", BASS: "低音口琴", CHORD: "和弦口琴"}[n] for n in missing))


def apply(path, check=check_installed):
    if path.suffix.lower() != ".mscz":
        raise ValueError("請先另存為 MuseScore 4 的 .mscz 檔案")
    with ZipFile(path) as z:
        files = z.namelist()
        roots = [n for n in files if "/" not in n and n.endswith(".mscx")]
        if len(roots) != 1 or len(set(files)) != len(files):
            raise ValueError("無法辨識唯一的主譜")
        parts = list(instruments(ET.fromstring(z.read(roots[0]))))
        if not parts:
            raise ValueError("找不到口琴聲部，請先用 HarpScore Ensemble 指定樂器")
        check({name for _, _, name in parts})
        audio = json.loads(z.read(AUDIO)) if AUDIO in files else {
            "activeSoundProfile": "MuseScore Basic", "aux": [], "tracks": [],
            "master": {"balance": 0, "fxChain": {}, "volumeDb": -6}}
        tracks = audio["tracks"]
        for pid, key, name in parts:
            matches = [t for t in tracks if str(t.get("partId")) == pid
                       and t.get("instrumentId") == key]
            if not matches:
                matches = [{"partId": pid, "instrumentId": key,
                            "out": {"balance": 0, "volumeDb": 0, "fxChain": {}},
                            "soloMuteState": {"mute": False, "solo": False}}]
                tracks.extend(matches)
            for track in matches:
                track["in"] = source(name)
        manifest = ET.fromstring(z.read(MANIFEST))
        refs = manifest.find("rootfiles")
        if refs.find("rootfile[@full-path='audiosettings.json']") is None:
            ET.SubElement(refs, "rootfile", {"full-path": AUDIO})
            updated = ET.tostring(manifest, encoding="utf-8", xml_declaration=True)
        else:
            updated = z.read(MANIFEST)
        for i in range(1, 10000):
            suffix = "" if i == 1 else f" {i}"
            out = path.with_name(f"{path.stem} - HarpScore{suffix}.mscz")
            try:
                handle = out.open("xb")
                break
            except FileExistsError:
                continue
        else:
            raise ValueError("副本名稱已用完")
        try:
            with handle, ZipFile(handle, "w", ZIP_DEFLATED) as dst:
                for n in files:
                    if n != AUDIO:
                        dst.writestr(n, updated if n == MANIFEST else z.read(n))
                dst.writestr(AUDIO, json.dumps(audio, ensure_ascii=False, indent=4))
        except BaseException:
            out.unlink()
            raise
        return out


def recent(name):
    index = Path.home() / "Library/Application Support/MuseScore/MuseScore4/recent_files.json"
    if WINDOWS:
        index = Path(os.environ["LOCALAPPDATA"]) / "MuseScore/MuseScore4/recent_files.json"
    if index.is_file():
        paths = [Path(p) for p in json.loads(index.read_text()) if isinstance(p, str)]
        matches = {p for p in paths if p.stem == name and p.suffix == ".mscz" and p.is_file()}
        if len(matches) == 1 and paths[0] in matches:
            return str(matches.pop())
    return ""


if __name__ == "__main__":
    try:
        result = recent(sys.argv[2]) if sys.argv[1] == "--recent" else str(apply(Path(sys.argv[1])))
        print(json.dumps({"path": result}))
    except (OSError, ValueError, KeyError, TypeError, BadZipFile, ET.ParseError) as exc:
        print(json.dumps({"error": str(exc)}))
        sys.exit(1)
