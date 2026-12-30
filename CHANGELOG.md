# What's new in Apex

## 2.3.1 - 2026-12-30

Logs that load, on the whole screen

- Logs load on phones again. Vercel refused the time that Apex sent.
- Full screen for all logs, with the button beside Share. Back leaves it.
- The controls slide away while you scroll down and return when you scroll up

## 2.3.0 - 2026-12-30

Updates in one tap, and a page that tells what is new

### Updates
- One button downloads and installs the new version, with its notes beside it. Look under More > Updates and what's new.
- No GitHub token any more. Apex removes the one saved on this phone.
- Checking also works when GitHub limits a shared mobile network
- After installing, a notification brings you back into Apex

### Fixed
- The "Watching" notification no longer comes back after every check once you swipe it away. It returns after a restart or an update; More > Notifications can turn it off for good.

## 2.2.1 - 2026-12-30

Logs with a past, and Analytics for 24 hours

- Logs now show every request, also those answered with a plain file, and go back as far as your plan keeps them. New ones appear by themselves.
- What functions print has its own view, with earlier lines and the live stream, which reconnects when Vercel ends it.
- The Analytics chart loads again instead of "limit should be <= 100".
- Clearer explanations when a site has no output or no cron jobs.

## 2.2.0 - 2026-12-30

Alerts that arrive while Apex is closed, and more of Vercel

### Notifications
- Apex now keeps checking while it is closed, after a restart of the phone and after an update. Android used to hold the checks back until the app was opened. While it runs, it shows a quiet notification with the build in progress.
- Allow "Run without battery limits" when Home asks for it. More > Notifications also opens the autostart page of phones that stop closed apps, sends a test alert, and sets how often to check.
- Alerts cover every team and token, have Visit and Details buttons, and can be turned off per project.

### New
- Search across projects, deployments, domains and settings, at the top of every tab
- Rolling releases: give a new version to some visitors first, go on or finish from the phone
- Redirects with a draft to publish or discard
- Global Config (once Edge Config): read and change values
- Members: invite, change roles, remove
- API tokens: see all of them and revoke lost ones
- Log drains
- Links that open a protected preview without a login
- Firewall: addresses that are always let through

## 2.1.0 - 2026-12-27

A fluid redesign.

- Every project has its own shape, colour and build history
- Home opens on a living status: live, building or failing
- Running builds show their progress, and projects swipe
- Cards grow into their screens, and the tab bar floats
- Prefer the 2.0 look? Appearance > Style > Classic

## 2.0.0 - 2026-12-27

Everything from the Vercel dashboard that the API offers, on your phone.

- **Home**: what needs attention, running builds, activity and spend
- **Observe**: web analytics, Speed Insights, observability and a full log viewer
- **Ship**: deployments with steps, checks, resources and files; environments, flags, variables and cron jobs
- **Protect**: firewall rules, attack mode and deployment protection
- **Team**: usage and billing, domains, webhooks, integrations, shared variables
- **Android**: notifications and two home-screen widgets
- **Appearance**: theme, accent, card style, corners, density and Home layout
