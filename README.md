# Apex

A mobile dashboard for Vercel, driven by an API token. Flutter, so the same code builds for Android and iOS.
Unofficial; not affiliated with Vercel.

- `lib/core` API client, encrypted session, cached/polling queries, formatting
- `lib/widgets` Geist-style components and page scaffolding
- `lib/screens` one file per area

The app calls `https://api.vercel.com` directly from the device. The token is kept in the Android Keystore / iOS
Keychain. Environment variable values are never written to disk.

On Android the app keeps checking for finished deployments while it is closed, sends notifications and keeps the two
home-screen widgets current. `WatchService` is a foreground service that runs `watchMain` in `lib/core/watcher.dart`:
every 1 or 3 minutes when nothing is building, every 20 seconds during a build. It starts again after a reboot or an
update. In "Saver" mode only Android's own background job runs, which can be hours late. No server is involved.

## Run and test

    flutter run
    flutter test

`--dart-define=API_BASE=http://localhost:8787` points a build at a different API host.

## Release

1. Raise `version` in `pubspec.yaml` (both the number and the part after `+`) and `appVersion` in `lib/core/updater.dart`.
2. Commit and push to `main`.

The push starts the Release workflow, which publishes the new version with the commit message as its notes. You can also
start it from Actions > Release > Run workflow, or run `tool/release.sh "What changed"` on a computer that has the
signing key.

The workflow needs one repository secret, `ANDROID_SIGNING`, holding the signing key and its password:

    tar -cz -C android apex-release.jks key.properties | base64 -w0

The script tests, builds, signs and publishes a GitHub release. Release builds are signed with
`android/apex-release.jks`, described by `android/key.properties`. Both are ignored by git. Keep a backup: Android only
installs an update that is signed with the same key.

## In-app updates (Android)

The app reads this repository's releases when it opens, at most every six hours. It downloads a newer version on
unmetered connections, checks its SHA-256 against GitHub's, and offers to install it. While the repository is private,
each phone needs a fine-grained GitHub token with read-only Contents access to this repository, entered under
Settings > App updates. The token is stored encrypted and is never part of the APK.

iOS needs a Mac with Xcode: `flutter build ipa`.
