# Pteropocket

Manage your **Pterodactyl / Hydrodactyl** game servers from your phone — a native
**Flutter** app for **Android and iPhone** with a dark UI modelled on
Hydrodactyl's own design language.

The app lives in [`app/`](app/README.md). It is one codebase for both platforms,
it talks straight to your panel's **Client API** with a **client API key**, and
it needs no proxy, no CORS configuration and no server of your own.

## Features

| Screen | What you get |
| --- | --- |
| Servers | live status, CPU / memory / disk meters, pull to refresh |
| Overview | start / stop / restart / kill (with confirms), live CPU sparkline, network, uptime, allocations, SFTP details, node, schedules |
| Console | real Wings websocket, live output, command history, auto-reconnect |
| Files | browse, edit text files, upload, download, rename, new folder, delete, zip / unzip |
| Players | whitelist, bans, ops, online players |
| Backups | list, create, delete, copy a signed download link |
| Schedules | cron schedules, tasks, run now |
| Network | allocations, primary port, copy address, make primary |
| Startup | startup command, egg variables |
| Databases | create, rotate password, delete, copy credentials |
| Activity | the server's audit log |
| Settings | multiple panels, key masking, remove account / remove all |

## Install on Android

1. Download `Pteropocket-latest.apk` from the
   [latest release](https://github.com/SSoggyTacoMan/PteroPocket/releases/latest).
2. Open it and allow your browser to install unknown apps when Android asks.
3. In the app, enter your panel's `https://` address and a client API key.

If an update fails with "App not installed", the new APK was signed with a
different key. Uninstall the old app first; you will need to add your panel
again.

There is no iOS download. Build it from source with Xcode.

## Build from source

```bash
cd app
flutter pub get
flutter run
```

Full details — how to create the API key, how the panel and websocket are spoken
to, and how the code is laid out — are in [`app/README.md`](app/README.md).

Requires Flutter 3.44+ (Dart 3.12+). Building for Android needs the Android SDK;
building for iOS needs Xcode and an Apple signing identity.

## Why a client key

A panel's client API key is bound to one panel account, so the app can only ever
do what that account may do, and the panel revokes it in one click. Pterodactyl
issues `ptlc_…` keys under **API Credentials**; Hydrodactyl issues `hydro_…`
keys under **Account → API Keys**. The key is stored in the device keychain and
is sent only to the panel URL you enter.

## Legacy web app

The repository root still holds the earlier plain-HTML PWA (`index.html`,
`js/`, `styles.css`, `sw.js`, `manifest.webmanifest`, `proxy/`, `icons/`).
The Flutter app does not use any of it. Say the word and it can be removed.
