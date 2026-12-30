![Apex: your Vercel projects, on your phone](docs/images/hero.webp)

# Apex

A mobile dashboard for Vercel, driven by an API token. Unofficial; not affiliated with Vercel.

**[Download for Android](https://github.com/Abenezer-Fekadu/apex/releases/latest)** and pick `arm64-v8a`, which fits
almost every phone (`armeabi-v7a` is for old 32-bit ones). Apex keeps itself up to date from there.

<table>
<tr>
<td align="center" width="25%"><img src="docs/images/home.webp" alt="Home screen: what needs attention, a running build and projects"><br><sub>Home</sub></td>
<td align="center" width="25%"><img src="docs/images/project.webp" alt="A project with its live site, page views and tools"><br><sub>Project</sub></td>
<td align="center" width="25%"><img src="docs/images/deployment.webp" alt="A deployment with its steps, source and domains"><br><sub>Deployment</sub></td>
<td align="center" width="25%"><img src="docs/images/logs.webp" alt="Live and past requests with their status"><br><sub>Logs</sub></td>
</tr>
<tr>
<td align="center" width="25%"><img src="docs/images/analytics.webp" alt="Visitors and page views by day and page"><br><sub>Analytics</sub></td>
<td align="center" width="25%"><img src="docs/images/firewall.webp" alt="Blocked traffic, attack mode and managed rules"><br><sub>Firewall</sub></td>
<td align="center" width="25%"><img src="docs/images/deploys.webp" alt="All deployments, grouped by day"><br><sub>Deployments</sub></td>
<td align="center" width="25%"><img src="docs/images/news.webp" alt="Release notes inside the app"><br><sub>What's new</sub></td>
</tr>
</table>

<sub>The screenshots show made-up projects.</sub>

## What it does

- **Ship**: deployments, build logs, rollbacks, rolling releases, variables, flags, domains and redirects
- **Observe**: analytics, Speed Insights, observability, requests and function logs
- **Protect**: firewall rules, attack mode and deployment protection
- **Know**: notifications while the app is closed, and two home-screen widgets
- **Manage**: usage, billing, members, tokens, webhooks and integrations

## Code

Flutter, so the same code builds for Android and iOS.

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
2. Describe the version at the top of `CHANGELOG.md`. The app shows it under More > Updates and what's new.
3. Commit and push to `main`.

The push starts the Release workflow, which publishes the new version with its part of `CHANGELOG.md` as notes. You can
also start it from Actions > Release > Run workflow, or run `tool/release.sh` on a computer that has the signing key.

The workflow needs one repository secret, `ANDROID_SIGNING`, holding the signing key and its password:

    tar -cz -C android apex-release.jks key.properties | base64 -w0

The script tests, builds, signs and publishes a GitHub release. Release builds are signed with
`android/apex-release.jks`, described by `android/key.properties`. Both are ignored by git. Keep a backup: Android only
installs an update that is signed with the same key.

## In-app updates (Android)

The app reads this repository's public releases when it opens, at most every six hours, without a token. It downloads a
newer version on unmetered connections, checks its SHA-256, and offers to install it. When GitHub's API turns a network
away, the app reads `update.json` from the latest release instead.

iOS needs a Mac with Xcode: `flutter build ipa`.
