#!/usr/bin/env bash
# Build GitHub Release metadata and a changelog from the commits since the
# previous v* tag. Writes release-notes.md and the step outputs used by
# .github/workflows/release.yml.
#
# Required environment (provided by GitHub Actions):
#   GITHUB_SHA, GITHUB_REF, GITHUB_REPOSITORY, GITHUB_OUTPUT
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PUBSPEC="$ROOT/app/pubspec.yaml"
NOTES="${GITHUB_WORKSPACE:-$ROOT}/release-notes.md"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

version="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$PUBSPEC" | head -n1)"
if [[ -z "$version" ]]; then
  echo "No version: in $PUBSPEC" >&2
  exit 1
fi

sha="${GITHUB_SHA:-$(git -C "$ROOT" rev-parse HEAD)}"
ref="${GITHUB_REF:-}"

tag="v$version"
if [[ "$ref" == refs/tags/* ]]; then
  tag="${ref#refs/tags/}"
elif git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  tagged_sha="$(git -C "$ROOT" rev-parse "$tag^{commit}")"
  if [[ "$tagged_sha" != "$sha" ]]; then
    # The app version was not bumped for this release. Keep the existing
    # stable tag and publish a unique prerelease instead of moving it.
    tag="$tag-${sha:0:7}"
  fi
fi

prev="$(git -C "$ROOT" describe --tags --abbrev=0 --match 'v*' "$sha^" 2>/dev/null || true)"
if [[ -n "$prev" ]]; then
  range="$prev..$sha"
  compare="https://github.com/${GITHUB_REPOSITORY:-Ethosa/thujia}/compare/${prev}...${tag}"
else
  # First release in the repository: keep the notes useful without a tag.
  range="-50"
  compare=""
fi

commits="$(git -C "$ROOT" log --no-merges --pretty=format:'- %s (%h)' "$range" \
  | sed 's/\[release\]//g' \
  | sed 's/[[:space:]]*$//')"
if [[ -z "$commits" ]]; then
  commits="- No changes recorded."
fi

prerelease=false
if [[ "$tag" != "v$version" ]]; then
  prerelease=true
  {
    echo "### ⚠️ Version tag already exists"
    echo
    echo "\`v$version\` is already taken, so this run publishes **$tag** as a prerelease."
    echo "Bump \`version:\` in \`app/pubspec.yaml\` before a stable \`[release]\`."
    echo
  } > "$NOTES"
else
  : > "$NOTES"
fi

{
  echo "## Thujia $version"
  echo
  echo "Built from \`$sha\`."
  echo
  echo "### Changes"
  echo
  echo "$commits"
  echo
  echo "### Assets"
  echo
  echo "- **Android:** arm64-v8a, armeabi-v7a, universal APKs"
  echo "- **Linux:** .deb, AppImage, pacman package, portable zip"
  echo "- **Windows:** portable zip, Inno Setup installer"
  if [[ -n "$compare" ]]; then
    echo
    echo "**Full changelog:** $compare"
  fi
} >> "$NOTES"

{
  echo "version=$version"
  echo "tag=$tag"
  echo "name=Thujia $version"
  echo "prerelease=$prerelease"
} >> "$OUT"

cat "$NOTES"
