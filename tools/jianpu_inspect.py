"""Orchestrate a private, fresh MuseScore render for harpscore_jianpu inspect."""
from collections import Counter
from hashlib import sha256
from html import escape
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from harpscore_jianpu import ROOT, convert, default_plugin_root, find_mscore
from jianpu_clearance import PlacementCheck, Planner, rejection
from jianpu_collisions import analyze, page_files
from jianpu_regression import compare


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def write_json(path, value):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, ensure_ascii=False, allow_nan=False)
        stream.write("\n")


def run(mscore, *args):
    process = subprocess.run([mscore, *map(str, args)], capture_output=True, text=True, timeout=600)
    if process.returncode:
        error = (process.stderr or process.stdout)[-500:]
        raise ValueError(f"MuseScore export failed (exit {process.returncode}): {error}")


def render(mscore, plugin, score, folder, midi=None):
    """Export and bind all pages. Studio 4.7.7 --extension only writes page one."""
    fingerprint = digest(score)
    folder.mkdir()
    geometry = plugin / "layout.json"
    geometry.unlink(missing_ok=True)
    uri = f"musescore://extensions/v1/{plugin.name}/jianpugeometry.qml"
    with tempfile.TemporaryDirectory() as work:
        first = Path(work) / "first.svg"
        run(mscore, score, "-o", first, "--extension", uri)
        if not geometry.is_file():
            raise ValueError("geometry missing. Check that --plugin-root is MuseScore's configured plugin folder")
        layout = json.loads(geometry.read_text(encoding="utf-8"))
        if layout["schema"] != 1 or not layout["pages"]:
            raise ValueError("invalid MuseScore geometry")
        if layout["pages"] == 1 and midi is None:
            shutil.copyfile(first, folder / "page-1.svg")
        else:
            job = Path(work) / "job.json"
            outputs = [str(folder / "page.svg")]
            if midi:
                outputs.append(str(midi))
            write_json(job, [{"in": str(score), "out": outputs}])
            run(mscore, "-j", job)
        pages = page_files(folder, layout["pages"])
        if digest(first) != digest(pages[0]) or digest(score) != fingerprint:
            raise ValueError("score or page one changed during export. Close edits and rerun")
    layout.update(scoreSha256=fingerprint, svgSha256={p.name: digest(p) for p in pages})
    if midi:
        layout["midiSha256"] = digest(midi)
    write_json(folder / "layout.json", layout)
    return layout


def locate_warnings(warnings, measures):
    """Only the layout passes below report absolute ticks. Planner ticks can be bar-relative."""
    result = []
    for warning in warnings:
        if warning.startswith(("Chord dynamic on staff ", "Check adjusted tuplet on staff ",
                               "Check positioned text on staff ",
                               "Check octave continuation against measure number at tick ")):
            match = re.search(r" at tick (\d+)\b", warning)
            if match:
                tick = int(match[1])
                bar = next((m for m in reversed(measures) if m["tick"] <= tick), None)
                if bar and bar["page"]:
                    warning = f'p. {bar["page"]} · m. {bar["measure"]} · {warning}'
        result.append(warning)
    return result


def write_index(output, summary, report, pages, initial_issues=None):
    """Make the local evidence browsable without a server or external assets."""
    def text(value):
        return escape(str(value if value is not None else "—"))

    music = {None: "未比對 · Not compared", True: "一致 · Unchanged",
             False: "有差異，請勿交付 · Changed, stop delivery"}[summary["musicUnchanged"]]
    with (output / "index.html").open("x", encoding="utf-8") as f:
        f.write("""<!doctype html><html lang="zh-Hant"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'unsafe-inline'">
<title>簡譜碰撞檢查 · Jianpu inspection</title>
<style>
body{font:1rem/1.6 system-ui;color:#122e38;max-width:70rem;margin:auto;padding:1rem;overflow-wrap:anywhere}
a{color:#005c71;text-underline-offset:.2em}h1{line-height:1.25}li{margin:.4em 0}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(21rem,100%),1fr));gap:1rem}
figure{padding:1rem;margin:0;border:1px solid #98afb2;border-radius:.5rem}
img{display:block;width:100%;height:auto}strong{display:block}
</style><main id="top"><h1>簡譜碰撞檢查 · <span lang="en">Jianpu inspection</span></h1>""")
        f.write(f'<p>HarpScore {text(summary["harpscore"])} · {text(summary["renderer"])}</p>'
                f'<p>{summary["pages"]} 頁 / pages · {summary["issues"]} 對 / pairs · '
                f'{len(summary["warnings"])} 項提醒 / warnings</p>'
                f'<p>原生事件與 MIDI / Native events and MIDI · {music}</p>'
                '<nav><a href="report/report.json">逐頁資料 / JSON</a>')
        if summary["musicUnchanged"] is not None:
            f.write(' · <a href="regression/pages.html">前後對照 / Compare pages</a>'
                    ' · <a href="regression/regression.json">音樂資料 / Regression</a>')
        f.write('</nav><p>請核對每頁，零項也可能漏報。'
                '<span lang="en">Inspect every page even when no overlap was detected.</span></p>')
        if summary.get("clearance"):
            fixes = summary["clearance"]
            f.write(f'<p><a href="clearance.json">避碰 / Clearance</a> · '
                    f'{fixes["before"]} → {summary["issues"]} 對 / pairs</p>')
            if fixes["cleared"]:
                f.write('<details><summary>初排局部圖 · Initial crops</summary><ul>')
                for job in fixes["jobs"]:
                    for n in job["targets"]:
                        issue = initial_issues[n-1]
                        f.write(f'<li><a href="initial/report/{text(issue["crop"])}">'
                                f'#{n} · p. {issue["page"]} · m. {issue["measure"]} · '
                                f'{text(" / ".join(issue["marks"]))}</a></li>')
                f.write('</ul></details>')
        if summary["warnings"]:
            f.write('<h2>人工確認 · Review</h2><ul>')
            for warning in summary["warnings"]:
                f.write(f'<li>{text(warning)}</li>')
            f.write('</ul>')
        f.write('<h2>全頁 · Pages</h2><ol>')
        for path, coverage in zip(pages, report["coverage"]):
            page, count = coverage["page"], coverage["issues"]
            f.write(f'<li><a href="svg/{text(path.name)}">第 {page} 頁 / Page {page}</a> · ')
            f.write(f'<a href="#p{page}">{count} 對 / pairs</a>' if count else "0 對 / pairs")
            f.write('</li>')
        f.write('</ol>')
        if report["issues"]:
            f.write('<h2>局部圖 · Details</h2><section>')
            seen = set()
            for issue in report["issues"]:
                page = issue["page"]
                anchor = "" if page in seen else f' id="p{page}"'
                seen.add(page)
                location = (f'p. {issue["page"]} · {text(issue["part"])} '
                            f'({text(issue["staff"])}) · m. {text(issue["measure"])}')
                label = ' × '.join(map(text, issue["marks"]))
                certainty = "較高 / high" if issue["confidence"] == "high" else "待確認 / review"
                estimate = " · 位置推估 / estimated" if issue.get("estimated") else ""
                crop = text(issue["crop"])
                beats = " × ".join(map(text, issue.get("ticks", [])))
                timing = f' · tick {beats}' if beats else ""
                f.write(f'<figure{anchor}><figcaption><strong>{location}</strong>{label}{timing}<br>'
                        f'可信度 / Confidence · {certainty}{estimate}</figcaption>'
                        f'<a href="report/{crop}"><img loading="lazy" width="840" height="480" '
                        f'alt="放大 / Enlarge {location} · {label}" src="report/{crop}"></a>'
                        f'<a href="svg/{text(pages[page-1].name)}">全頁 / Full page</a> · '
                        '<a href="#top">回頁首 / Back to top</a></figure>')
            f.write('</section>')
        f.write('</main></html>')


def try_clearance(source, output, mscore, plugin, layout, conversion, report, jobs):
    """An unverified trial cannot replace the first conversion."""
    trial = output / "trial"
    trial.mkdir(mode=0o700)
    target = trial / "numbered.mscz"
    result = convert(source, target, mscore, isolated_dir=plugin, clearance=jobs)
    write_json(trial / "conversion.json", result)
    if result.get("errors") or result["verify"] or not result["staves"]:
        raise ValueError("clearance trial failed, first conversion kept. See trial/conversion.json")
    changed = render(mscore, plugin, target, trial / "svg", trial / "after.mid")
    if (trial / "after.mid").read_bytes() != (output / "before.mid").read_bytes():
        raise ValueError("clearance trial changed playback, first conversion kept. Do not deliver")
    placements = PlacementCheck(jobs)
    candidate = analyze(target, trial / "svg", trial / "report", check_page=placements.check_page)
    reason = rejection(report, candidate, layout, changed, jobs)
    if placements.pending:
        reason = "moved text not clear in reopened render"
    if result.get("clearanceApplied") != len(jobs):
        reason = "ambiguous or protected placement"
    if Counter(result["warnings"]) - Counter(conversion["warnings"]):
        reason = "new conversion warning"
    if reason:
        shutil.rmtree(trial)
        return layout, conversion, report, reason

    # Keep the exact first edition for local visual comparison. Publish the
    # summary last, so an interrupted inspection never looks complete.
    initial = output / "initial"
    initial.mkdir(mode=0o700)
    result["output"] = str(output / "numbered.mscz")
    for name in ("numbered.mscz", "svg", "after.mid", "report", "conversion.json"):
        if name == "conversion.json":
            write_json(initial / name, dict(conversion, output=str(initial / "numbered.mscz")))
            (output / name).unlink()
            write_json(output / name, result)
        else:
            (output / name).rename(initial / name)
            (trial / name).rename(output / name)
    shutil.rmtree(trial)
    return changed, result, candidate, None


def inspect_score(source, output, rebuild=False, mscore=None, plugin_root=None):
    source, output = Path(source).resolve(), Path(output).absolute()
    if not source.is_file() or source.suffix not in {".mscz", ".mscx"}:
        raise ValueError("expected a saved .mscz or .mscx score")
    initial = digest(source)
    mscore = find_mscore(mscore)
    root = Path(plugin_root or default_plugin_root()).expanduser()
    root.mkdir(parents=True, exist_ok=True)
    output.mkdir(parents=True, mode=0o700)
    score = source
    music = None
    version = None
    # A unique URI isolates FileIO sidecars and avoids replacing the installed
    # plugin. All subprocesses run synchronously and stop on the first failure.
    with tempfile.TemporaryDirectory(dir=root, prefix="hsaudit") as temp:
        plugin = Path(temp)
        shutil.copyfile(Path(__file__).with_name("JianpuGeometry.qml"), plugin / "JianpuGeometry.qml")
        if rebuild:
            original = render(mscore, plugin, source, output / "before-svg", output / "before.mid")
            score = output / "numbered.mscz"
            conversion = convert(source, score, mscore, isolated_dir=plugin)
            write_json(output / "conversion.json", conversion)
            if conversion.get("errors") or conversion["verify"] or not conversion["staves"]:
                raise ValueError("conversion failed or no harmonica staves. See conversion.json")
            version = conversion["version"]
        layout = render(mscore, plugin, score, output / "svg", output / "after.mid" if rebuild else None)
        planner = Planner(source, score, conversion, original, layout) if rebuild else None
        report = analyze(score, output / "svg", output / "report", planner.suggest if planner else None)
        initial_issues = report["issues"]
        clearance = None
        if rebuild:
            jobs = list(planner.jobs.values())
            count = len(report["issues"])
            reason = None
            if (output / "before.mid").read_bytes() != (output / "after.mid").read_bytes():
                reason = "initial MIDI mismatch, corrections skipped"
            elif jobs:
                layout, conversion, report, reason = try_clearance(
                    source, output, mscore, plugin, layout, conversion, report, jobs)
            clearance = dict(before=count, cleared=count - len(report["issues"]), jobs=jobs, rejected=reason)
            write_json(output / "clearance.json", clearance)
    if initial != digest(source):
        raise ValueError("input changed during inspection")
    if rebuild:
        regression = compare(source, score, output / "before.mid", output / "after.mid",
                             output / "regression", output / "before-svg", output / "svg")
        music = regression["ok"]
    summary = {
        "schema": 1, "harpscore": (ROOT / "VERSION").read_text().strip(),
        "plugin": version, "renderer": report["coverage"][0]["renderer"],
        "fontsRequested": sorted({m["font"] for m in layout["marks"] if m["font"] not in ("", "Undefined")}),
        "sourceSha256": initial, "scoreSha256": report["scoreSha256"],
        "pages": report["pages"], "issues": len(report["issues"]),
        "warnings": report["warnings"] + (locate_warnings(conversion["warnings"], layout["measures"])
                                          if rebuild else []),
        "musicUnchanged": music, "report": "report/report.json",
    }
    if clearance:
        summary["clearance"] = clearance
        summary["warnings"].extend(planner.skipped)
        if clearance["rejected"]:
            summary["warnings"].append("First layout kept · " + clearance["rejected"])
    write_index(output, summary, report, page_files(output / "svg", report["pages"]), initial_issues)
    write_json(output / "summary.json", summary)
    return summary
