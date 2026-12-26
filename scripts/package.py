"""Package the canonical handbook and portable skill (standard library only)."""
import argparse
from io import BytesIO
import json
from pathlib import Path
import subprocess
from xml.etree import ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SECTIONS = ("guide", "rules", "engraving", "history")
SKILL_FILES = ("SKILL.md", "AGENTS.md", "LICENSE", "VERSION")
SKILL_DIRS = ("docs", "docs-en", "profiles", "layouts", "pieces", "tools", "plugins", "examples", "agents")
EXCLUDED = {"dist", "node_modules", ".git", ".openai", "__pycache__", ".DS_Store",
            "last-layout.txt", "last-run.json", "renderer-geometry.json"}
OWNERSHIP = ".harpscore-package.json"


def included(path):
    return not any(part in EXCLUDED for part in path.parts) and not path.name.endswith((".pyc", ".autosave", "~"))


def files_in(folder):
    return sorted(p for p in (ROOT / folder).rglob("*") if p.is_file() and included(p.relative_to(ROOT)))


def doc_manifest():
    """Read the deliberately small YAML frontmatter schema without dependencies."""
    records = []
    for path in files_in("docs"):
        if path.suffix != ".md":
            continue
        text = path.read_text(encoding="utf-8")
        if not text.startswith("---\n") or "\n---\n" not in text[4:]:
            raise ValueError(f"Missing frontmatter: {path.relative_to(ROOT)}")
        header = text[4:].split("\n---\n", 1)[0]
        fields = dict(line.split(":", 1) for line in header.splitlines() if line.strip())
        fields = {key: value.strip() for key, value in fields.items()}
        relative = path.relative_to(ROOT)
        section = relative.parts[1] if len(relative.parts) > 2 else ""
        records.append({"path": relative.as_posix(), "section": section,
                        "title": fields["title"], "order": int(fields["order"]),
                        "summary": fields["summary"]})
    return sorted(records, key=lambda r: (
        SECTIONS.index(r["section"]) if r["section"] in SECTIONS else len(SECTIONS),
        r["order"], r["path"]))


def archive(path, files):
    path.parent.mkdir(parents=True, exist_ok=True)
    write_zip(path, files)


def write_zip(output, files):
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as target:
        for name, data in sorted(files.items()):
            item = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            item.compress_type = zipfile.ZIP_DEFLATED
            item.create_system = 3
            item.external_attr = (0o100755 if name.endswith(".command") else 0o100644) << 16
            target.writestr(item, data)


def ensemble_templates(kit):
    templates = {}
    for template in json.loads(kit["layouts/ensemble-templates.json"]):
        layout = "layouts/summer/" + template["layout"]
        stem = "harpscore-" + template["id"]
        root = ET.fromstring(kit[layout + ".mscx"])
        score = root.find("Score")
        parts = score.findall("Part")
        staves = score.findall("Staff")
        frame = staves[0].find("VBox")
        title = next(text for text in frame.findall("Text") if text.findtext("style") == "title")
        for text in frame.findall("Text"):
            if text is not title:
                frame.remove(text)
        title.find("text").text = template["title"]
        frame.find("boxAutoSize").text = "1"
        ET.SubElement(score, "metaTag", name="workTitle").text = template["title"]
        for part, staff in zip(parts, staves):
            part.find("Staff").set("id", staff.get("id"))
            voice = staff.find("Measure/voice")
            for tag in ("KeySig", "Tempo"):
                mark = voice.find(tag)
                if mark is not None:
                    voice.remove(mark)
            instrument = part.find("Instrument")
            if instrument.get("id") == "bass-harmonica":
                for tag in ("concertClefType", "transposingClefType"):
                    voice.find(f"Clef/{tag}").text = "F8vb"
                instrument.find("clef").text = "F8vb"
            for bar in range(8):
                if bar:
                    voice = ET.SubElement(ET.SubElement(staff, "Measure"), "voice")
                rest = ET.SubElement(voice, "Rest")
                ET.SubElement(rest, "durationType").text = "measure"
                ET.SubElement(rest, "duration").text = "4/4"

        members = {
            stem + ".mscx": ET.tostring(root, encoding="utf-8", xml_declaration=True),
            "score_style.mss": kit[layout + ".mss"],
        }
        container = ET.Element("container")
        rootfiles = ET.SubElement(container, "rootfiles")
        for name in members:
            ET.SubElement(rootfiles, "rootfile", {"full-path": name})
        members["META-INF/container.xml"] = ET.tostring(container, encoding="utf-8", xml_declaration=True)
        output = BytesIO()
        write_zip(output, members)
        templates[f"templates/{stem}.mscz"] = output.getvalue()
    return templates


def source_files(target):
    names = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode().split("\0")
    result = {}
    for name in sorted(set(names) - {""}):
        relative = Path(name)
        path = ROOT / relative
        if included(relative) and path.is_file() and not path.resolve().is_relative_to(target.resolve()):
            result[relative.as_posix()] = path.read_bytes()
    return result


def plain_text_references(kit, docs):
    references = {}
    profiles = [p.relative_to(ROOT).as_posix() for p in files_in("profiles")]
    version = kit["VERSION"].decode().strip()
    for folder, suffix, language in (("docs", "", "Traditional Chinese"), ("docs-en", "-en", "English")):
        paths = [f"{folder}/{Path(record['path']).relative_to('docs').as_posix()}" for record in docs]
        full = f"llms-full{suffix}.txt"
        references[full] = "\n\n".join(
            f"# FILE: {name}\n{kit[name].decode()}"
            for name in ["SKILL.md", "AGENTS.md", *paths, *profiles]
        ).encode()
        references[f"llms{suffix}.txt"] = (
            f"# HarpScore {version}\n\n"
            "MuseScore Jianpu conversion and engraving for harmonica, with an agent-readable arranging skill.\n\n"
            f"Handbook language: {language}\n"
            "Agent entrypoint: SKILL.md\n"
            f"Contract: {folder}/guide/agent-contract.md\n"
            f"Jianpu plugin and verification: {folder}/engraving/jianpu-plugin.md\n"
            f"Full rules and decisions: {full}\n"
            f"Layout validation: {folder}/guide/tryout.md\n"
            "Profile: profiles/skyhong.json\n"
            "Repository: https://github.com/skyhong2002/harpscore\n"
            "MuseScore plugin: downloads/harpscore-musescore-plugin.zip\n"
            "Bilingual agent skill: downloads/harpscore-skill.zip\n"
        ).encode()
    return references


def build(out=None):
    target = Path(out) if out is not None else ROOT / "dist"
    target = target.resolve()
    if target == ROOT or ROOT.is_relative_to(target):
        raise ValueError("Output must not contain the repository")
    # site/dist is the Astro build output; packages are added next to its pages.
    for folder in SKILL_DIRS + ("scripts", "tests", "site", ".git"):
        if target.is_relative_to(ROOT / folder) and not target.is_relative_to(ROOT / "site" / "dist"):
            raise ValueError(f"Output must not overwrite {folder}")
    target.mkdir(parents=True, exist_ok=True)
    docs = doc_manifest()
    kit = {name: (ROOT / name).read_bytes() for name in SKILL_FILES}
    for folder in SKILL_DIRS:
        kit.update({p.relative_to(ROOT).as_posix(): p.read_bytes() for p in files_in(folder)})
    templates = ensemble_templates(kit)
    generated = {
        **kit,
        **{"downloads/" + name: data for name, data in templates.items()},
        **plain_text_references(kit, docs),
    }
    downloads = {
        "harpscore-skill.zip": {"harpscore/" + name: data for name, data in kit.items()},
        "agent-kit.zip": kit,
        "harpscore-musescore-plugin.zip": {
            "LICENSE": kit["LICENSE"],
            **{"harpscore/" + Path(name).name: data for name, data in kit.items()
               if Path(name).parent == Path("plugins/HarpScore") and Path(name).suffix in {".qml", ".js", ".py"}},
        },
        "harpscore-musescore-templates.zip": {
            **templates,
            **{name: data for name, data in kit.items()
               if name == "LICENSE" or name.startswith("layouts/") or
               (name.startswith("pieces/") and (Path(name).parts[2] in {"scores", "events"} or
                                                 Path(name).parts[2:] in [("piece.json",), ("README.md",), ("verification.json",)]))},
        },
        "source.zip": source_files(target),
    }
    installer = dict(downloads["harpscore-musescore-plugin.zip"])
    for name in ("Install HarpScore.command", "install.py", "README.txt"):
        installer[name] = (ROOT / "scripts/macos" / name).read_bytes()
    installer["Sounds/README.txt"] = b"Place the HarpScore sound library here before installation. See ../README.txt.\n"
    downloads["harpscore-macos.zip"] = {"HarpScore/" + n: data for n, data in installer.items()}
    owned = set(generated) | {"downloads/" + name for name in downloads}
    journal = target / OWNERSHIP
    if journal.exists():
        for name in set(json.loads(journal.read_text())) - owned:
            stale = target / name
            if stale.resolve().is_relative_to(target) and stale.is_file():
                stale.unlink()
    for name, data in sorted(generated.items()):
        path = target / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    for name, files in downloads.items():
        archive(target / "downloads" / name, files)
    journal.write_text(json.dumps(sorted(owned), indent=2) + "\n")
    print(f"Packaged {len(docs)} chapters and {len(downloads)} reproducible downloads in {target}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "dist")
    parser.add_argument("--manifest", action="store_true", help="Print the documentation manifest as JSON")
    args = parser.parse_args()
    if args.manifest:
        print(json.dumps(doc_manifest(), ensure_ascii=False, indent=2))
    else:
        build(args.out)
