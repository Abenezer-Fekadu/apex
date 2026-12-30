#!/usr/bin/env bash
# Builds, signs and publishes the version in pubspec.yaml as a GitHub release. Installed apps update from it.
# The notes are that version's part of CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=${UPDATE_REPO:-Abenezer-Fekadu/apex}
version=$(sed -n 's/^version: \([0-9.]*\)+.*/\1/p' pubspec.yaml)
notes=$(awk -v v="$version" '/^## /{on=($2==v); next} on' CHANGELOG.md | sed '/./,$!d')
[ -n "$notes" ] || { echo "CHANGELOG.md says nothing about $version." >&2; exit 1; }
[ "${1:-}" != --notes ] || { echo "$notes"; exit; }
[ -f android/key.properties ] || { echo "android/key.properties is missing: updates need the original signing key." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
flutter analyze
flutter test
flutter build apk --release --split-per-abi
mkdir -p release
files=()
assets='[]'
for abi in arm64-v8a armeabi-v7a; do
  name="Apex-$version-$abi.apk"
  cp "build/app/outputs/flutter-apk/app-$abi-release.apk" "release/$name"
  files+=("release/$name")
  assets=$(jq --arg name "$name" --arg url "https://github.com/$repo/releases/download/v$version/$name" \
    --arg digest "sha256:$(sha256sum "release/$name" | cut -d' ' -f1)" --argjson size "$(wc -c < "release/$name")" \
    '. + [{name: $name, size: $size, digest: $digest, browser_download_url: $url}]' <<< "$assets")
done
# The same facts as GitHub's API, for phones on networks that the API turns away.
jq -n --arg tag "v$version" --arg body "$notes" --argjson assets "$assets" \
  '{tag_name: $tag, draft: false, prerelease: false, body: $body, assets: $assets}' > release/update.json
git push origin HEAD
gh release create "v$version" "${files[@]}" release/update.json --repo "$repo" --target "$(git rev-parse HEAD)" --title "Apex $version" --notes "$notes"
