#!/usr/bin/env python3
"""Prepare libXray for dual-core packaging.

Problem: libbox.aar and libXray.aar both ship gomobile `go.Seq` (loads "box"
vs "gojni"). They cannot share one ClassLoader.

Solution:
  1. Pack libXray Java classes into assets/libxray.dex (loaded via DexClassLoader
     in the :xray process with parent=boot, so go.Seq from libXray is isolated).
  2. Ship only JNI (.so) from a stripped AAR — no go.* / libXray.* in the main DEX.
"""
from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "app"
AAR_SRC = APP / "android" / "app" / "libs" / "libXray.aar"
AAR_JNI = APP / "android" / "app" / "libs" / "libXray-jni.aar"
DEX_OUT = APP / "android" / "app" / "src" / "main" / "assets" / "libxray.dex"
STUB_OUT = APP / "android" / "app" / "libs" / "libXray-stub.jar"


def _sdk_candidates() -> list[Path]:
    found: list[Path] = []
    for key in ("ANDROID_SDK_ROOT", "ANDROID_HOME"):
        raw = __import__("os").environ.get(key)
        if raw:
            found.append(Path(raw))
    props = APP / "android" / "local.properties"
    if props.exists():
        for line in props.read_text(encoding="utf-8").splitlines():
            if line.startswith("sdk.dir="):
                found.append(
                    Path(line.split("=", 1)[1].strip().replace("\\\\", "\\"))
                )
                break
    found.append(Path(r"E:\Android\Sdk"))
    found.append(Path.home() / "Android" / "Sdk")
    # Preserve order, drop duplicates.
    out: list[Path] = []
    seen: set[Path] = set()
    for p in found:
        if p not in seen:
            seen.add(p)
            out.append(p)
    return out


def find_d8() -> Path:
    # ANDROID_HOME/cmdline-tools and build-tools on Linux CI.
    for sdk in _sdk_candidates():
        bts = sorted((sdk / "build-tools").glob("*"), reverse=True)
        for bt in bts:
            for name in ("d8.bat", "d8"):
                p = bt / name
                if p.exists():
                    return p
        for name in ("d8.bat", "d8"):
            p = sdk / "cmdline-tools" / "latest" / "bin" / name
            if p.exists():
                return p
        # sdkmanager layout: cmdline-tools/latest/lib (d8 is a shell wrapper)
        p = sdk / "cmdline-tools" / "latest" / "bin" / "d8"
        if p.exists():
            return p
    which = shutil.which("d8")
    if which:
        return Path(which)
    raise SystemExit(
        "d8 not found. Set ANDROID_HOME / ANDROID_SDK_ROOT or install build-tools."
    )


def main() -> None:
    if not AAR_SRC.exists():
        raise SystemExit(f"missing {AAR_SRC}")

    d8 = find_d8()
    DEX_OUT.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="libxray_prep_") as tmp:
        tmp_path = Path(tmp)
        extract = tmp_path / "aar"
        extract.mkdir()
        with zipfile.ZipFile(AAR_SRC) as zf:
            zf.extractall(extract)

        classes = extract / "classes.jar"
        if not classes.exists():
            raise SystemExit("classes.jar missing in libXray.aar")

        # DEX for isolated ClassLoader in :xray process.
        dex_dir = tmp_path / "dex"
        dex_dir.mkdir()
        cmd = [str(d8), "--output", str(dex_dir), "--min-api", "24", str(classes)]
        print("running:", " ".join(cmd))
        subprocess.check_call(cmd)
        dex_files = list(dex_dir.glob("*.dex"))
        if not dex_files:
            raise SystemExit("d8 produced no dex")
        if len(dex_files) == 1:
            shutil.copy2(dex_files[0], DEX_OUT)
        else:
            # Multidex from d8 — concatenate is wrong; merge with d8 --main-dex-list
            # or pack as zip. Use first + warn, or re-run with --release.
            merged = tmp_path / "merged"
            merged.mkdir()
            subprocess.check_call(
                [str(d8), "--output", str(merged), "--min-api", "24", *[str(p) for p in dex_files]]
            )
            out = list(merged.glob("*.dex"))
            if len(out) != 1:
                # Fall back: store as jar of dex files named classes.dex, classes2.dex
                # DexClassLoader only takes one dex path — use zip.
                zip_dex = DEX_OUT.with_suffix(".zip")
                with zipfile.ZipFile(zip_dex, "w") as z:
                    for i, p in enumerate(sorted(dex_files)):
                        name = "classes.dex" if i == 0 else f"classes{i + 1}.dex"
                        z.write(p, name)
                print(f"WARNING: multi-dex → wrote {zip_dex}; prefer single dex")
                raise SystemExit(f"d8 produced {len(dex_files)} dex files; unexpected for tiny jar")
            shutil.copy2(out[0], DEX_OUT)

        # Stub jar for compileOnly (same classes; not packaged into APK via implementation).
        shutil.copy2(classes, STUB_OUT)

        # JNI-only AAR: strip Java classes so go.Seq is not merged into main DEX.
        jni_root = tmp_path / "jni_aar"
        jni_root.mkdir()
        for name in ("AndroidManifest.xml", "proguard.txt", "R.txt"):
            src = extract / name
            if src.exists():
                shutil.copy2(src, jni_root / name)
        jni_src = extract / "jni"
        if jni_src.exists():
            shutil.copytree(jni_src, jni_root / "jni")
        # Empty classes.jar (Android requires it).
        empty_jar = jni_root / "classes.jar"
        with zipfile.ZipFile(empty_jar, "w"):
            pass
        if AAR_JNI.exists():
            AAR_JNI.unlink()
        with zipfile.ZipFile(AAR_JNI, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for p in jni_root.rglob("*"):
                if p.is_file():
                    zf.write(p, p.relative_to(jni_root).as_posix())

    print(f"OK dex={DEX_OUT} ({DEX_OUT.stat().st_size} bytes)")
    print(f"OK jni={AAR_JNI} ({AAR_JNI.stat().st_size} bytes)")
    print(f"OK stub={STUB_OUT} ({STUB_OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
