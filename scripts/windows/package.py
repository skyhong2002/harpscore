"""Pack Windows binaries and original sound data. Run in the SDK build directory."""
from pathlib import Path
import os
import hashlib
from io import BytesIO
import json
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

w = Path(os.environ["W"])
for name, sha in [("mac.zip", "8fc957d0cb2330492a6166b742a9cd59a98350fdca61795c4c1899fb25121584"),
                  ("py.zip", "76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0")]:
    with (w / name).open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != sha:
            raise ValueError(name)
with ZipFile(w / "payload.zip", "w", ZIP_DEFLATED) as out:
    for src in Path("plugins/HarpScore").iterdir():
        if src.suffix in {".qml", ".js", ".py"}:
            out.write(src, "harpscore/" + src.name)
    out.write("LICENSE", "harpscore/LICENSE")
    out.write("LICENSE", "Sounds/HarpScore-LICENSE.txt")
    out.write("llvm/LICENSE.TXT", "harpscore/LLVM-LICENSE.txt")
    out.write("public.sdk/LICENSE.txt", "harpscore/Steinberg-LICENSE.txt")
    out.writestr("harpscore/Decoder.txt", "dr_flac by David Reid (MIT-0). https://github.com/mackron/dr_libs")
    out.write("install.py")
    out.write(w / "decode.exe", "decode.exe")
    with ZipFile(w / "py.zip") as py:
        for n in py.namelist():
            out.writestr("harpscore/runtime/" + n, py.read(n))
    with ZipFile(w / "mac.zip") as original:
        bank = ZipFile(BytesIO(original.read("HarpScore/Sounds/HarpScore.hsbank")))
    hashes = json.loads(bank.read("hashes.json"))
    for role in ("Bass", "Chord"):
        name = "HarpScore " + role + ".vst3"
        out.write(w / (role + ".vst3"), "Sounds/" + name + "/Contents/x86_64-win/" + name)
    for n in bank.namelist():
        if n.endswith(".sf2.flac"):
            dst = "Sounds/HarpScore Chromatic.sf2.flac"
        elif "/Contents/Resources/" in n:
            dst = "Sounds/HarpScore " + ("Bass" if "Bass" in n else "Chord") + ".vst3/Contents/Resources/" + n.split("/")[-1]
        else:
            continue
        if n.endswith(".flac"):
            out.writestr(dst[:-5] + ".sha256", hashes[n[:-5]])
        out.writestr(dst, bank.read(n), ZIP_STORED)
