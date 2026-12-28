#!/usr/bin/env python3
"""Inject a dylib into a decrypted iOS IPA and prepare it for signing.

Usage:
    python patch_ipa.py <decrypted.ipa> <tweak.dylib> <out-unsigned.ipa>

Needs: python -m pip install lief
The output is NOT signed. Sign it with Sideloadly or zsign before installing.
"""
import argparse
import os
import plistlib
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path


def find_app(root: Path) -> Path:
    payload = root / "Payload"
    if not payload.is_dir():
        sys.exit("[-] Payload/ not found - is this an IPA?")
    apps = sorted(p for p in payload.iterdir() if p.is_dir() and p.suffix == ".app")
    if not apps:
        sys.exit("[-] no .app bundle inside Payload/")
    return apps[0]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("dylib", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--name", default=None, help="filename for the dylib inside Frameworks/")
    args = parser.parse_args()

    if not args.ipa.is_file():
        sys.exit(f"[-] IPA not found: {args.ipa}")
    if not args.dylib.is_file():
        sys.exit(f"[-] dylib not found: {args.dylib}")

    dylib_name = args.name or args.dylib.name
    if not dylib_name.endswith(".dylib"):
        dylib_name += ".dylib"

    try:
        import lief
    except ImportError:
        sys.exit("[-] lief is required: python -m pip install lief")

    with tempfile.TemporaryDirectory(prefix="ffipa_") as tmp:
        work = Path(tmp)
        with zipfile.ZipFile(args.ipa) as zf:
            zf.extractall(work)

        app = find_app(work)
        info_path = app / "Info.plist"
        if not info_path.is_file():
            sys.exit(f"[-] Info.plist missing in {app.name}")
        with info_path.open("rb") as f:
            info = plistlib.load(f)

        executable_name = info.get("CFBundleExecutable")
        if not executable_name:
            sys.exit("[-] CFBundleExecutable missing from Info.plist")
        executable = app / executable_name
        if not executable.is_file():
            sys.exit(f"[-] executable not found: {executable}")

        frameworks = app / "Frameworks"
        frameworks.mkdir(exist_ok=True)
        target_dylib = frameworks / dylib_name
        shutil.copy2(args.dylib, target_dylib)
        os.chmod(target_dylib, 0o755)
        os.chmod(executable, 0o755)

        load_path = f"@executable_path/Frameworks/{dylib_name}"
        fat = lief.MachO.parse(str(executable))
        if fat is None:
            sys.exit("[-] failed to parse the executable as Mach-O")

        added = 0
        for index in range(fat.size):
            binary = fat.at(index)
            if binary.add_library(load_path) is not None:
                added += 1
        if added == 0:
            sys.exit("[-] LIEF could not add the load command to any slice")
        fat.write(str(executable))

        # Makes Documents/ visible in the Files app so the il2cpp dump can be pulled off-device.
        info["UIFileSharingEnabled"] = True
        info["LSSupportsOpeningDocumentsInPlace"] = True
        with info_path.open("wb") as f:
            plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)

        args.out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(args.out, "w", zipfile.ZIP_DEFLATED) as zf:
            for path in sorted(work.rglob("*")):
                if path.is_file():
                    zf.write(path, path.relative_to(work).as_posix())

    print(f"[+] injected {dylib_name} -> {load_path} ({added} arch slice(s))")
    print(f"[+] unsigned IPA: {args.out}")
    print("[*] next: sign with Sideloadly, or zsign -k cert.p12 -p pass -m profile.mobileprovision -o signed.ipa <this.ipa>")


if __name__ == "__main__":
    main()
