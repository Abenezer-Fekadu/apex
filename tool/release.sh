#!/usr/bin/env bash
# Builds, signs and publishes the version in pubspec.yaml as a GitHub release. Installed apps update from it.
#   tool/release.sh "What changed"
set -euo pipefail
cd "$(dirname "$0")/.."
notes=${1:?Usage: tool/release.sh \"What changed\"}
repo=${UPDATE_REPO:-Abenezer-Fekadu/apex}
version=$(sed -n 's/^version: \([0-9.]*\)+.*/\1/p' pubspec.yaml)
[ -f android/key.properties ] || { echo "android/key.properties is missing: updates need the original signing key." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
flutter analyze
flutter test
flutter build apk --release --split-per-abi
mkdir -p release
files=()
for abi in arm64-v8a armeabi-v7a; do
  cp "build/app/outputs/flutter-apk/app-$abi-release.apk" "release/Apex-$version-$abi.apk"
  files+=("release/Apex-$version-$abi.apk")
done
git push origin HEAD
gh release create "v$version" "${files[@]}" --repo "$repo" --target "$(git rev-parse HEAD)" --title "Apex $version" --notes "$notes"
