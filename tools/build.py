#!/usr/bin/env python3
"""Build Factorio mod zips from the extracted trees in patched/.

Writes to builds/ (test builds, never the deployed set). One zip per mod, root folder inside the zip is
the plain mod name with no version suffix, matching the zips Factorio's own portal downloads produce and
the ones already deployed here.

    python build-mod-zips.py                # build and check the structure
    python build-mod-zips.py --check-load   # also make Factorio load each zip and prove it

Forward slashes in the entry names are the reason this is Python and not Compress-Archive: Windows
PowerShell 5.1 writes backslash separators into the archive, which some tools (and Factorio's own
unpacker on other platforms) will not read back as directories.

WHY --check-load EXISTS. On 2026-08-09 two freshly built zips did not appear in the game at all - no
error, no warning, absent from the mod list. Half an hour went into suspecting this script before the
real cause turned up: a crashed first launch had written mod-list.json with "enabled": false, and
Factorio ignores a disabled mod silently. Structural checks cannot tell you a zip is loadable. Only
loading it can. --check-load builds a throwaway profile, enables the mod explicitly, runs --dump-data,
and greps the log for "Loading mod <name> <version>".

ON SKIPPING. Every check either runs or is named in the summary. A check that cannot run must never be
allowed to read as a check that passed - the script exits non-zero if any check was skipped for a reason
other than an explicit flag, and prints what did not run either way. (Principle borrowed from the
parallel E-Tech session, which found five silent skips behind one flat "VERIFY OK".)
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

# The script lives in tools/, so the project root is one level up.
PROJECT = Path(__file__).resolve().parent.parent
# One mod per project folder now. The source tree is named for the mod, not for a version, so a
# version bump is an info.json edit and nothing else.
SOURCE_DIRS = [PROJECT / "logistic-memory-unit"]
OUTPUT_DIR = PROJECT / "releases"

# The portable install: the one whose version can actually be read from a script. The Steam copy runs
# FactorioAchievementEnabler's version.dll proxy, which prints patcher output and swallows --version.
FACTORIO_EXE = Path(r"C:\Users\Eli Tellez\Nextcloud\Projects\Factorio\bin\x64\factorio.exe")
FACTORIO_CONFIG = Path(r"C:\Users\Eli Tellez\Nextcloud\Projects\Factorio\config\config.ini")

# Never ship these into a mod zip.
EXCLUDED_NAMES = {".git", ".gitignore", ".gitattributes", "__pycache__", "Thumbs.db", "desktop.ini"}

REQUIRED_IN_ZIP = ("info.json", "LICENSE", "control.lua", "data.lua")


def build(source: Path, allow_mismatch: bool) -> tuple[Path, str, str]:
    info = json.loads((source / "info.json").read_text(encoding="utf-8"))
    name, version = info["name"], info["version"]

    if not (source / "LICENSE").is_file():
        sys.exit(f"ERROR: {source.name} has no LICENSE file - refusing to build (MIT requires it)")

    expected_dir = name
    if source.name != expected_dir:
        msg = f"folder is {source.name} but info.json says {expected_dir}"
        if not allow_mismatch:
            sys.exit(
                f"ERROR: {msg}. The source folder must be named for the mod. Fix it, or pass"
                f" --allow-name-mismatch."
            )
        print(f"  warning: {msg} (allowed by --allow-name-mismatch)")

    files = sorted(
        p for p in source.rglob("*")
        if p.is_file() and not any(part in EXCLUDED_NAMES for part in p.relative_to(source).parts)
    )

    # Explicit directory entries, matching what the portal's own zips contain.
    dirs = {""}
    for path in files:
        parent = path.relative_to(source).parent
        for part in [parent, *parent.parents]:
            if part.as_posix() != ".":
                dirs.add(part.as_posix())

    OUTPUT_DIR.mkdir(exist_ok=True)
    target = OUTPUT_DIR / f"{name}_{version}.zip"

    # Write to a temp name in the same folder and rename into place at the end. A rename within one
    # volume is atomic, so a reader only ever sees the old complete zip or the new complete one.
    # On 2026-08-09 Factorio launched mid-write and reported "Reading file info in package ... failed",
    # which reads exactly like a corrupt mod and is not - the file was simply half-written at that
    # instant. Anything that writes a zip a running game might open needs this.
    staging = target.with_suffix(".zip.tmp")
    with zipfile.ZipFile(staging, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for d in sorted(dirs):
            entry = f"{name}/{d}/" if d else f"{name}/"
            info_entry = zipfile.ZipInfo(entry)
            info_entry.external_attr = 0x10  # FILE_ATTRIBUTE_DIRECTORY
            zf.writestr(info_entry, b"")
        for path in files:
            zf.write(path, f"{name}/{path.relative_to(source).as_posix()}")

    os.replace(staging, target)  # atomic within the volume

    print(f"  {target.name}  {len(files)} files  {target.stat().st_size / 1024:.0f} KB")
    return target, name, version


def install(target: Path, dest_dir: Path) -> None:
    """Copy a built zip into a mods folder without ever exposing a partial file.

    Same reasoning as the staged build: the destination may be read by a game starting up at any moment.
    shutil.copy2 straight onto the final name is exactly how a half-written zip gets loaded.
    """
    dest = dest_dir / target.name
    staging = dest_dir / (target.name + ".tmp")
    shutil.copy2(target, staging)

    # Check inside its own block and record the verdict. Deleting the temp while the ZipFile is still
    # open raises PermissionError on Windows and leaves the broken temp sitting in the mods folder -
    # found by deliberately feeding this function a corrupt zip, which is the only way that surfaces.
    problem = None
    try:
        with zipfile.ZipFile(staging) as zf:
            bad = zf.testzip()
            if bad:
                problem = f"corrupt entry {bad}"
            elif not any(n.endswith("/info.json") for n in zf.namelist()):
                problem = "no info.json"
    except (zipfile.BadZipFile, OSError) as exc:
        problem = f"will not open ({exc})"

    if problem:
        staging.unlink(missing_ok=True)
        sys.exit(f"ERROR: {target.name} failed its integrity check after copying ({problem})"
                 f" - not installed, {dest.name} left as it was")

    # The rename can still fail: on Windows a running Factorio holds its loaded mod zips open, and
    # os.replace onto a locked file raises PermissionError. Clean up the staging copy rather than leaving
    # a stray .tmp in the player's mods folder - the first version of this did exactly that.
    try:
        os.replace(staging, dest)
    except PermissionError:
        staging.unlink(missing_ok=True)
        sys.exit(
            f"ERROR: cannot replace {dest.name} - the file is locked.\n"
            f"       Factorio is almost certainly running; close it and run this again.\n"
            f"       Nothing was changed and no temporary file was left behind."
        )
    print(f"  installed {dest}")


def check_structure(target: Path) -> None:
    with zipfile.ZipFile(target) as zf:
        bad = zf.testzip()
        if bad:
            sys.exit(f"ERROR: corrupt entry {bad} in {target.name}")
        roots = {entry.split("/")[0] for entry in zf.namelist()}
        if len(roots) != 1:
            sys.exit(f"ERROR: {target.name} has {len(roots)} root folders, Factorio needs exactly 1")
        root = roots.pop()
        for required in REQUIRED_IN_ZIP:
            if f"{root}/{required}" not in zf.namelist():
                sys.exit(f"ERROR: {target.name} is missing {required}")


def check_load(zips: list[tuple[Path, str, str]]) -> None:
    """Prove Factorio actually loads each zip, in a throwaway profile."""
    with tempfile.TemporaryDirectory(prefix="fmz-load-") as tmp:
        profile = Path(tmp)
        mods = profile / "mods"
        mods.mkdir()

        # A full config with only write-data repointed. A minimal hand-written one makes the GUI prompt
        # "Configuration file has invalid contents" - harmless headless, but confirming it would repoint
        # write-data at the live install.
        cfg_text = FACTORIO_CONFIG.read_text(encoding="utf-8")
        # Lambda, not a replacement string: a Windows path is full of backslashes and re.sub would read
        # them as escapes ("bad escape \U").
        cfg_text = re.sub(r"(?m)^write-data=.*$", lambda _m: f"write-data={profile}", cfg_text)
        cfg = profile / "config.ini"
        cfg.write_text(cfg_text, encoding="utf-8", newline="")

        entries = []
        for target, name, _version in zips:
            shutil.copy2(target, mods / target.name)
            entries.append({"name": name, "enabled": True})
        # Enable explicitly. A mod present but "enabled": false is ignored in total silence - that is the
        # exact failure this whole function exists to make impossible to miss.
        (mods / "mod-list.json").write_text(
            json.dumps({"mods": [{"name": "base", "enabled": True}, *entries]}, indent=2),
            encoding="utf-8",
        )

        proc = subprocess.run(
            [str(FACTORIO_EXE), "--config", str(cfg), "--dump-data"],
            capture_output=True, text=True, cwd=str(FACTORIO_EXE.parent), timeout=300,
        )
        log = proc.stdout + proc.stderr

        failed = []
        for _target, name, version in zips:
            if re.search(rf"Loading mod {re.escape(name)} {re.escape(version)}\b", log):
                print(f"  loaded: {name} {version}")
            else:
                failed.append(f"{name} {version}")
        if failed:
            tail = "\n".join(log.splitlines()[-25:])
            sys.exit(f"ERROR: Factorio did not load: {', '.join(failed)}\n--- log tail ---\n{tail}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check-load", action="store_true",
                    help="run Factorio headless and prove each zip loads")
    ap.add_argument("--allow-name-mismatch", action="store_true",
                    help="permit a source folder whose name disagrees with its info.json version")
    ap.add_argument("--install", metavar="MODS_DIR", type=Path,
                    help="atomically install the built zips into a mods folder "
                         r"(e.g. %%APPDATA%%\Factorio\mods)")
    args = ap.parse_args()

    skipped = []
    built = []
    for source in SOURCE_DIRS:
        if not source.is_dir():
            sys.exit(f"ERROR: missing source tree {source}")
        print(source.name)
        target, name, version = build(source, args.allow_name_mismatch)
        check_structure(target)
        built.append((target, name, version))

    if args.check_load:
        if not FACTORIO_EXE.is_file():
            sys.exit(f"ERROR: --check-load asked for but factorio.exe is not at {FACTORIO_EXE}")
        if not FACTORIO_CONFIG.is_file():
            sys.exit(f"ERROR: --check-load asked for but no config to copy at {FACTORIO_CONFIG}")
        print("load check (headless, throwaway profile)")
        check_load(built)
    else:
        skipped.append("load check - does Factorio actually load these zips (--check-load)")

    if args.install:
        if not args.install.is_dir():
            sys.exit(f"ERROR: --install target is not a directory: {args.install}")
        print(f"install -> {args.install}")
        for target, _name, _version in built:
            install(target, args.install)
    else:
        skipped.append("install into a mods folder (--install MODS_DIR)")

    print()
    if skipped:
        print(f"BUILD OK, but {len(skipped)} check(s) did NOT run:")
        for s in skipped:
            print(f"  - {s}")
    else:
        print("BUILD OK (every check ran)")


if __name__ == "__main__":
    main()
