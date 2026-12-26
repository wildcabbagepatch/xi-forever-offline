"""Check Mac Wine add-ons without touching boot files, accounts, settings or saves.

From an extracted Apple add-on artifact, use Python 3.9+:
    python3 wine_addons.py
    python3 wine_addons.py --ashita /path/to/test/Ashita --log /path/to/logs/ashita.log --record --out run.json

Alternatively pass --artifacts /path/to/extracted/artifact from a kit checkout.
After setup and a test run, the packaged Mac launcher can also run this:
    ./XI-Forever-Offline --run "$PWD/dev/apple-tests/wine_addons.py" --artifacts /path/to/artifact --ashita ./Ashita --log ./logs/ashita.log --record --out run.json
Only tester observations can establish feature behavior. The launcher replaces
ashita.log every Play. A fresh log may still contain no add-on diagnostics.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys
import zipfile


PREFIX = "XIFO/ashita/addons/"
NAME = r"[a-zA-Z0-9_-]+"
FILES = {".lua", ".png", ".wav", ".mp3", ".ttf", ".bin"}
SPECIAL = {
    "autologin": "Start via a character card only. Ashita may keep a newer stock copy.",
    "discordpresence": "Only test if sharing Discord activity is intended. Check /drp.",
    "dlss5": "Skip this on Apple GPUs. The RTX pipeline is unavailable.",
    "stinkshell": "Only test if online chat is intended. Inspect /stink without sending a message.",
    "vanasync": "Enable in Options > Addons before Play so the local player starts.",
    "venture": "Open Ventures through Squads.",
    "worldmonitor": "Enable in Options > Addons before Play so the local monitor starts. Open /wm.",
    "xitrove": "Use Play with an eligible test world. Respect the launcher's eligibility check.",
    "port": "Switch on Port travel window under Rules before Play. Open /port.",
}
OBSERVED = {"": "untested", "l": "loaded_only", "f": "load_failed", "a": "feature_failed",
            "r": "relog_failed", "p": "passed"}
DLL_CHECKS = {
    "addons": "Confirm /addon list works and shows the expected startup set.",
    "minimap": "Confirm the map draws and updates after zoning.",
    "winefix": "Check for a once-per-second hitch while moving.",
    "xipivot": "Check the chosen overlay after a fresh start. This is a PlayOnline plugin.",
    "headsup": "Test HeadsUp separately from Nameplate.",
    "nameplate": "Test Nameplate separately from HeadsUp.",
    "truefps": "Test TrueFPS separately from fps.",
    "xiuiplus": "Check interface rendering and input after zoning.",
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_plan(folder):
    inventory = (folder / "Apple-Addons.json").read_bytes()
    audit = json.loads(inventory)
    if audit["format"] != 1 or audit["issues"]:
        raise ValueError("Expected a clean format 1 inventory.")
    source = folder / "mac-manifest.json"
    if source.exists():
        if source.is_symlink() or source.stat().st_size > 4_000_000:
            raise ValueError("Invalid manifest.")
        manifest = source.read_bytes()
    else:
        with zipfile.ZipFile(folder / "XI-Apple-Tests.zip") as bundle:
            if bundle.namelist().count("manifest.json") != 1 or bundle.getinfo("manifest.json").file_size > 4_000_000:
                raise ValueError("Invalid manifest.")
            manifest = bundle.read("manifest.json")
    data = json.loads(manifest)
    plan, plugins = {}, {}
    for key, entry in audit["components"].items():
        if entry["kind"] in ("Plugin", "POL plugin"):
            name = entry["name"].lower()
            path = entry.get("check") or f"plugins/{name}.dll"
            if (not re.fullmatch(NAME, name) or name in plugins
                    or not re.fullmatch(r"(?:pol)?plugins/[A-Za-z0-9_-]+\.dll", path, re.I)):
                raise ValueError("Invalid DLL reference.")
            plugins[name] = path
        if not key.startswith(("kit/", "helper/")):
            continue
        name = entry["name"]
        if not re.fullmatch(NAME, name) or key.split("/")[1] != name.lower() or name in plan:
            raise ValueError("Invalid add-on name.")
        if any(not entry[field].isprintable() for field in ("activation", "test")):
            raise ValueError("Invalid test text.")
        plan[name] = dict(mode=entry["activation"], test=entry["test"], helper=key.startswith("helper/"), files={})
    if not plan or sorted(data["addons"]) != sorted(plan):
        raise ValueError("Use both files from one Apple add-on artifact.")
    seen = set()
    for path, digest in data["files"].items():
        if not path.startswith(PREFIX):
            continue
        rel = path[len(PREFIX):]
        parts = rel.split("/")
        if (len(parts) < 2 or parts[0] not in plan or rel.casefold() in seen
                or any(not re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_. -]*", p) or p.endswith((" ", ".")) for p in parts)
                or (Path(rel).suffix.lower() not in FILES and parts[-1] != "LuaGB-LICENSE.txt")
                or not re.fullmatch("[0-9a-f]{64}", digest)):
            raise ValueError("Invalid add-on manifest path or digest.")
        plan[parts[0]]["files"][rel] = digest
        seen.add(rel.casefold())
    if any(f"{name}/{name}.lua" not in row["files"] for name, row in plan.items()):
        raise ValueError("Missing add-on entry point.")
    if "addons" not in plugins:
        raise ValueError("No Ashita add-ons plugin reference.")
    return plan, plugins, {"inventory_sha256": sha(inventory), "manifest_sha256": sha(manifest)}


def check_files(base, expected):
    """Read only listed resources under addons/. Compare Lua with the audit's LF convention."""
    problems = {}
    for rel, wanted in expected.items():
        path = base / "addons" / rel
        try:
            if path.resolve() != path:
                problems[rel] = "linked"
            elif not path.is_file():
                problems[rel] = "missing"
            elif path.stat().st_size > 64 * 1024 * 1024:
                problems[rel] = "oversize"
            else:
                data = path.read_bytes()
                if path.suffix.lower() in {".lua", ".txt"}:
                    data = data.replace(b"\r\n", b"\n")
                if sha(data) != wanted:
                    problems[rel] = "changed"
        except (RuntimeError, OSError):
            problems[rel] = "unreadable"
    return problems


# Show only line numbers and fixed categories. A line may contain credentials,
# usernames or chat. Never copy its text or path into the report.
LOAD_ERROR = re.compile(r"\b(?:failed to load|could not load|error loading)\s+(?:the\s+)?add-?on\s*[:=]?\s*"
                        r"['\"\[]?(" + NAME + r")(?![a-zA-Z0-9_-])", re.I)
LUA_LOCATION = re.compile(r"\baddons[/\\](" + NAME + r")[/\\][^:\r\n]*?\.lua:\d+:", re.I)
RUNTIME = {
    "Visual C++ runtime": re.compile(r"unimplemented function.*(?:msvcp|vcruntime)|(?:msvcp|vcruntime)\w*\.dll.*not found", re.I),
    "Ashita Lua plugin": re.compile(r"(?:failed to load|could not load|not found).*\baddons\.dll\b|\baddons\.dll\b.*not found", re.I),
    "Wine exception": re.compile(r"\bunhandled (?:page fault|exception)\b", re.I),
}


def hints(log, plan):
    known = {n.lower(): n for n in plan}
    found = {}
    with log.open("rb") as stream:
        for number, raw in enumerate(stream, 1):
            line = raw[:8192].replace(b"\0", b"").decode("utf-8", errors="replace")
            for pattern, category in ((LOAD_ERROR, "load error"), (LUA_LOCATION, "Lua location")):
                match = pattern.search(line)
                if match and match[1].lower() in known:
                    found.setdefault(known[match[1].lower()], {}).setdefault(category, number)
            for category, pattern in RUNTIME.items():
                if pattern.search(line):
                    found.setdefault("_runtime", {}).setdefault(category, number)
    return found


def observe():
    while True:
        answer = input("Enter skip, L loaded only, F load failed, A feature failed, R relog failed, P passed > ").strip().lower()
        if answer in OBSERVED:
            return OBSERVED[answer]


def run(plan, plugins, ids, ashita=None, log=None, record=False):
    log_hits = hints(log, plan) if log else {}
    report = {"format": 1, **ids, "log_checked": bool(log), "runtime_hints": log_hits.get("_runtime", {}),
              "addons": {}, "plugins": {}, "observations_are_self_reported": True}
    print("Use a disposable offline world. Check /addon list before loading anything. Test one at a time.")
    print("Mark passed only after checking the feature, zoning and relogging on macOS under Wine.")
    print("File matches and log silence do not establish a pass. Keep all logs local.")
    if ashita:
        ashita = ashita.resolve(strict=True)
        if not (ashita / "addons").is_dir():
            raise ValueError("Choose an installed test Ashita folder.")
    print("\nDLL checks. Some are optional. Only test DLLs installed and enabled for this run.")
    for plugin, rel in plugins.items():
        present = (ashita / rel).is_file() if ashita else None
        label = "unchecked" if present is None else "present" if present else "absent"
        print(f"{rel} ({label})", DLL_CHECKS.get(plugin, "Check the plugin's feature and relog."))
        report["plugins"][plugin] = {"present": present,
                                     "observation": observe() if record and present else "untested"}
    host = report["plugins"]["addons"]
    if host["present"] is False:
        print("Check plugins/addons.dll in this Ashita installation before testing Lua.")
    for reason, number in report["runtime_hints"].items():
        print(f"Review {reason} at log line {number}. Check Wine and the 32-bit Visual C++ installation.")
    for name, row in plan.items():
        print(f"\n{name} ({row['mode']})")
        problems = check_files(ashita, row["files"]) if ashita else {}
        evidence = {"file_count": len(row["files"]), "files": "unchecked" if not ashita else
                    "review" if problems else "matched", "file_issues": problems,
                    "log_hints": log_hits.get(name, {}), "observation": "untested"}
        report["addons"][name] = evidence
        if problems:
            print(f"Review {len(problems)} file(s) against this release. First issue {next(iter(problems.items()))}.")
        elif ashita:
            print(f"Matched {len(row['files'])} files.")
        for category, number in evidence["log_hints"].items():
            print(f"Review {category} at log line {number}.")
        if name.lower() in SPECIAL:
            print(SPECIAL[name.lower()])
        elif row["mode"] == "Optional" and not problems:
            print(f"If absent from /addon list, try /addon load {name}")
        else:
            print("Check the launcher selection and /addon list.")
        print(row["test"])
        if name.lower() == "dlss5":
            evidence["observation"] = "unsupported_hardware"
        elif record and host["present"] and (not problems or (row["helper"] and
                problems.get(f"{name}/{name}.lua") == "changed")):
            evidence["observation"] = observe()
        # A stock character-card helper can legitimately differ. Keep its observed
        # behavior separate from verification of the kit's own version.
        evidence["verified"] = (evidence["observation"] == "passed" and evidence["files"] == "matched"
                                and host["observation"] == "passed" and not evidence["log_hints"]
                                and not report["runtime_hints"])
    rows = report["addons"]
    report["observations"] = dict(Counter(item["observation"] for item in rows.values()))
    report["verified_count"] = sum(item["verified"] for item in rows.values())
    print(f"\n{report['verified_count']} of {len(rows)} verified by the tester with matched files and no flagged hints.")
    print("DLL observations are counted separately. Skip the optional ones you do not use.")
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--artifacts", type=Path, default=Path.cwd(), help="Folder with Apple-Addons.json and mac-manifest.json or XI-Apple-Tests.zip")
    parser.add_argument("--ashita", type=Path, help="Compare add-on files in this disposable Ashita installation")
    parser.add_argument("--log", type=Path, help="Read one fresh Ashita/Wine log and retain diagnostic line numbers only")
    parser.add_argument("--record", action="store_true", help="Prompt for each tester observation")
    parser.add_argument("--out", type=Path, help="Write a new JSON report without raw logs or local paths")
    parser.add_argument("--require-all", action="store_true", help="Exit 1 if any managed Lua item is unverified, including RTX")
    args = parser.parse_args(argv)
    if args.record and not (args.ashita and args.out):
        parser.error("--record requires --ashita and --out")
    if args.out and args.out.exists():
        parser.error("Choose a new output file.")
    try:
        report = run(*read_plan(args.artifacts), args.ashita, args.log, args.record)
        if args.out:
            with args.out.open("x", encoding="utf-8") as stream:
                json.dump(report, stream, indent=2, sort_keys=True)
                stream.write("\n")
    except (OSError, EOFError, ValueError, RuntimeError, TypeError, AttributeError, KeyError, zipfile.BadZipFile) as error:
        parser.error(f"Check the inputs or choose a fresh output file ({type(error).__name__}).")
    return int(args.require_all and report["verified_count"] != len(report["addons"]))


if __name__ == "__main__":
    sys.exit(main())
