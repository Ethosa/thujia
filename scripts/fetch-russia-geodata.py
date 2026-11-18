#!/usr/bin/env python3
"""Download Russia geo routing files for Thujia (Xray + sing-box).

Sources: https://github.com/runetfreedom/russia-v2ray-rules-dat (release branch)

Writes:
  app/assets/geodata/geoip.dat   (~18 MB, desktop sidecar only — not in APK)
  app/assets/geodata/geosite.dat (~70 MB, same)
  app/assets/geodata/geoip-ru.srs
  app/assets/geodata/geosite-ru-available-only-inside.srs
  app/assets/geodata/manifest.json  (sha256 + sizes + download URLs)

The Flutter asset bundle on Android ships only the tiny .srs files + manifest.
geoip.dat / geosite.dat are copied next to the Windows/Linux binary at pack time.

Regenerate: py -3 scripts/fetch-russia-geodata.py
"""

from __future__ import annotations

import hashlib
import json
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "app" / "assets" / "geodata"

BASE = "https://raw.githubusercontent.com/runetfreedom/russia-v2ray-rules-dat/release"

FILES = (
    ("geoip.dat", f"{BASE}/geoip.dat"),
    ("geosite.dat", f"{BASE}/geosite.dat"),
    (
        "geoip-ru.srs",
        f"{BASE}/sing-box/rule-set-geoip/geoip-ru.srs",
    ),
    (
        "geosite-ru-available-only-inside.srs",
        f"{BASE}/sing-box/rule-set-geosite/geosite-ru-available-only-inside.srs",
    ),
)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def download(name: str, url: str, dest: Path) -> None:
    print(f"fetch {name} …")
    dest.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "Thujia-geodata-fetch/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = resp.read()
    dest.write_bytes(data)
    print(f"  -> {dest} ({len(data)} bytes)")


def main() -> int:
    manifest: dict[str, dict[str, object]] = {}
    for name, url in FILES:
        dest = OUT / name
        download(name, url, dest)
        manifest[name] = {
            "bytes": dest.stat().st_size,
            "sha256": sha256(dest),
            "url": url,
        }
    (OUT / "manifest.json").write_text(
        json.dumps({"files": manifest}, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"wrote manifest ({len(manifest)} files) -> {OUT / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
