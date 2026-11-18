#!/usr/bin/env python3
"""Extract isolated olcRTC gomobile dex/JNI assets from build/olcrtc.aar."""
from __future__ import annotations

import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

from prepare_libxray import find_d8

ROOT = Path(__file__).resolve().parents[1]
AAR = ROOT / "build" / "olcrtc.aar"
ASSETS = ROOT / "app" / "android" / "app" / "src" / "main" / "assets"
DEX = ASSETS / "olcrtc.dex"
JNI = ASSETS / "olcrtc-gojni-arm64.so"


def main() -> None:
    if not AAR.exists():
        raise SystemExit(f"missing {AAR}")
    d8 = find_d8()
    ASSETS.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="olcrtc_prep_") as tmp:
        root = Path(tmp)
        with zipfile.ZipFile(AAR) as zf:
            zf.extractall(root)
        classes = root / "classes.jar"
        native = root / "jni" / "arm64-v8a" / "libgojni.so"
        if not classes.exists() or not native.exists():
            raise SystemExit("olcrtc AAR is missing classes.jar or arm64 libgojni.so")
        dex_dir = root / "dex"
        dex_dir.mkdir()
        subprocess.check_call(
            [str(d8), "--output", str(dex_dir), "--min-api", "26", str(classes)]
        )
        dex_files = list(dex_dir.glob("*.dex"))
        if len(dex_files) != 1:
            raise SystemExit(f"expected one olcRTC dex, got {len(dex_files)}")
        shutil.copy2(dex_files[0], DEX)
        shutil.copy2(native, JNI)
    print(f"OK dex={DEX} ({DEX.stat().st_size} bytes)")
    print(f"OK jni={JNI} ({JNI.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
