#!/usr/bin/env python3
"""Download EasyList + AdGuard Base and extract ||domain^ hosts for Thujia DNS adblock.

Sources:
  https://easylist.to/easylist/easylist.txt
  https://filters.adtidy.org/extension/chromium/filters/2.txt

Writes a *compact* app/assets/adblock_domains.txt — full EasyList is ~60k hosts and
OOMs / stalls Xray+sing-box on phones when inlined as routing rules.

Regenerate: py -3 scripts/build-adblock-domains.py
"""

from __future__ import annotations

import re
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "app" / "assets" / "adblock_domains.txt"
CACHE = ROOT / "tmp" / "adblock"

# Hard cap for inlined domain_suffix / domain: rules (mobile memory + match cost).
MAX_DOMAINS = 2500

SOURCES = (
    ("easylist.txt", "https://easylist.to/easylist/easylist.txt"),
    (
        "adguard-base.txt",
        "https://filters.adtidy.org/extension/chromium/filters/2.txt",
    ),
)

DOMAIN_RE = re.compile(
    r"^\|\|([a-z0-9](?:[a-z0-9\-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9\-]*[a-z0-9])?)+)(?:[\^/]|$)",
    re.I,
)

BLOCK_EXACT = {
    "com",
    "net",
    "org",
    "ru",
    "io",
    "co",
    "uk",
    "de",
    "fr",
    "info",
    "biz",
    "me",
    "tv",
    "cc",
    "google.com",
    "googleapis.com",
    "gstatic.com",
    "fonts.gstatic.com",
    "youtube.com",
    "youtu.be",
    "facebook.com",
    "fbcdn.net",
    "instagram.com",
    "whatsapp.com",
    "messenger.com",
    "apple.com",
    "icloud.com",
    "microsoft.com",
    "live.com",
    "office.com",
    "windows.net",
    "amazon.com",
    "amazonaws.com",
    "cloudfront.net",
    "akamaihd.net",
    "akamaized.net",
    "cloudflare.com",
    "cloudflare.net",
    "fastly.net",
    "jsdelivr.net",
    "unpkg.com",
    "yandex.ru",
    "yandex.net",
    "ya.ru",
    "mail.ru",
    "vk.com",
    "ok.ru",
    "userapi.com",
    "telegram.org",
    "t.me",
    "discord.com",
    "discordapp.com",
    "twitter.com",
    "x.com",
    "twimg.com",
    "reddit.com",
    "github.com",
    "githubusercontent.com",
    "gitlab.com",
    "wikipedia.org",
    "wikimedia.org",
    "mozilla.org",
    "firefox.com",
}

# Must look like ads/trackers — raw EasyList blocks too many site CDNs for DNS reject.
AD_HINT = (
    "ads",
    "ad.",
    "advert",
    "doubleclick",
    "analytics",
    "tracking",
    "tracker",
    "pixel",
    "banner",
    "promo",
    "marketing",
    "sponsor",
    "adnxs",
    "pagead",
    "syndication",
    "googlesyndication",
    "googleadservices",
    "google-analytics",
    "googletag",
    "adserver",
    "adsystem",
    "adtech",
    "advertising",
    "metrics",
    "telemetry",
    "stat.",
    "stats.",
    "counter",
    "click.",
    "clicks.",
    "retarget",
    "remarket",
    "affiliate",
    "beacon",
    "collect.",
)

# Always keep these even if hint matching would miss them.
SEED = {
    "doubleclick.net",
    "googleadservices.com",
    "googlesyndication.com",
    "googletagservices.com",
    "google-analytics.com",
    "googletagmanager.com",
    "adservice.google.com",
    "2mdn.net",
    "adnxs.com",
    "adsrvr.org",
    "criteo.com",
    "criteo.net",
    "amazon-adsystem.com",
    "taboola.com",
    "outbrain.com",
    "scorecardresearch.com",
    "moatads.com",
    "rubiconproject.com",
    "pubmatic.com",
    "casalemedia.com",
    "yandexadexchange.net",
    "an.yandex.ru",
    "mc.yandex.ru",
    "yabs.yandex.ru",
    "bs.yandex.ru",
    "match.yandex.ru",
    "adfox.ru",
    "ads.adfox.ru",
    "adriver.ru",
    "ads.vk.com",
    "ads.vk.ru",
    "tns-counter.ru",
    "hotjar.com",
    "mixpanel.com",
    "appsflyer.com",
    "adjust.com",
    "branch.io",
    "clarity.ms",
    "bat.bing.com",
    "facebook.net",
    "connect.facebook.net",
    "ads-twitter.com",
    "ads.linkedin.com",
    "ad.mail.ru",
    "top-fwz1.mail.ru",
    "s.youtube.com",
    "ads.youtube.com",
    "video-ad-stats.googlesyndication.com",
}

PROTECTED_PARENTS = (
    "google.com",
    "gstatic.com",
    "youtube.com",
    "facebook.com",
    "apple.com",
    "microsoft.com",
    "amazon.com",
    "cloudflare.com",
    "yandex.ru",
    "mail.ru",
    "vk.com",
    "telegram.org",
    "github.com",
    "wikipedia.org",
)


def looks_like_ad(d: str) -> bool:
    if d in SEED:
        return True
    return any(h in d for h in AD_HINT)


def is_valid_domain(d: str) -> bool:
    d = d.lower().strip(".")
    if not d or d in BLOCK_EXACT:
        return False
    if "/" in d or " " in d:
        return False
    for parent in PROTECTED_PARENTS:
        if d == parent or d.endswith("." + parent):
            if not looks_like_ad(d):
                return False
    if len(d) > 253:
        return False
    labels = d.split(".")
    if len(labels) < 2:
        return False
    for lab in labels:
        if not lab or len(lab) > 63 or lab.startswith("-") or lab.endswith("-"):
            return False
        if not re.fullmatch(r"[a-z0-9\-]+", lab):
            return False
    return True


def extract(path: Path) -> tuple[set[str], set[str]]:
    domains: set[str] = set()
    exceptions: set[str] = set()
    for raw in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("!") or line.startswith("["):
            continue
        if any(x in line for x in ("##", "#@#", "#?#", "#$#", "#%#")):
            continue
        is_exc = line.startswith("@@")
        body = line[2:] if is_exc else line
        if body.startswith("/") and body.count("/") >= 2:
            continue
        m = DOMAIN_RE.match(body)
        if not m:
            continue
        host = m.group(1).lower()
        if not is_valid_domain(host):
            continue
        if is_exc:
            rest = body[m.end() :]
            if rest.startswith("$") and rest not in ("$", "$important"):
                continue
            if rest and not rest.startswith("$"):
                continue
            exceptions.add(host)
        else:
            domains.add(host)
    return domains, exceptions


def prune_covered(domains: set[str]) -> list[str]:
    """Drop host if a shorter suffix is already blocked (domain_suffix match)."""
    ordered = sorted(domains, key=lambda d: (d.count("."), len(d), d))
    kept: list[str] = []
    kept_set: set[str] = set()
    for d in ordered:
        covered = False
        parts = d.split(".")
        for i in range(1, len(parts)):
            parent = ".".join(parts[i:])
            if parent in kept_set:
                covered = True
                break
        if covered:
            continue
        kept.append(d)
        kept_set.add(d)
    return sorted(kept)


def prefer_short(domains: list[str], limit: int) -> list[str]:
    """Keep shortest suffixes first — better domain_suffix coverage under a cap."""
    ranked = sorted(domains, key=lambda d: (d.count("."), len(d), d))
    return ranked[:limit]


def download(name: str, url: str, *, force: bool = False) -> Path:
    CACHE.mkdir(parents=True, exist_ok=True)
    dest = CACHE / name
    if dest.exists() and dest.stat().st_size > 1000 and not force:
        print(f"cache {dest} ({dest.stat().st_size} bytes)")
        return dest
    print(f"fetch {url}")
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "ThujiaAdblockBuilder/1.0"},
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        dest.write_bytes(resp.read())
    print(f"  -> {dest} ({dest.stat().st_size} bytes)")
    return dest


def main() -> None:
    import sys

    force = "--force" in sys.argv
    paths = [download(name, url, force=force) for name, url in SOURCES]
    all_domains: set[str] = set(SEED)
    all_exc: set[str] = set()
    for path in paths:
        d, e = extract(path)
        print(f"{path.name}: domains={len(d)} exceptions={len(e)}")
        all_domains |= d
        all_exc |= e

    # Keep only ad/tracker-looking hosts (+ SEED). Full lists crash mobile cores.
    filtered = {d for d in (all_domains - all_exc) if looks_like_ad(d) and is_valid_domain(d)}
    pruned = prune_covered(filtered)
    capped = prefer_short(pruned, MAX_DOMAINS)
    print(
        f"merged_raw={len(all_domains - all_exc)} "
        f"ad_hint={len(filtered)} pruned={len(pruned)} capped={len(capped)}"
    )
    header = (
        "# Compact ad/tracker domains from EasyList + AdGuard Base.\n"
        f"# Cap={MAX_DOMAINS}; only hosts matching ad hints (+ seed). Full lists OOM on phone.\n"
        "# https://easylist.to/easylist/easylist.txt\n"
        "# https://filters.adtidy.org/extension/chromium/filters/2.txt\n"
        "# Regenerated: py -3 scripts/build-adblock-domains.py\n"
    )
    text = header + "\n".join(sorted(capped)) + "\n"
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT} ({len(capped)} domains, {len(text)} bytes)")


if __name__ == "__main__":
    main()
