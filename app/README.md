# Pteropocket

A native client for **Pterodactyl** and **Hydrodactyl** panels, for Android and
iPhone. One Flutter codebase, with a deep blue-slate UI: `#0B0F19` canvas,
`#16202D` cards, sky `#38BDF8` accent, a soft static aurora, Schibsted
Grotesk + Manrope, and a system monospace console.

It talks to the panel's **Client API** with a **client API key**, exactly like
the panel's own web UI does. No proxy, no CORS config, no server of your own.

## What it does

- **Servers** — live state and CPU / memory / disk meters, search by name, port
  or node, online / offline filters, pull to refresh
- **Overview** — start / stop / restart / kill, live CPU sparkline, network and
  uptime, allocations, SFTP details, node, schedules (with "run now")
- **Console** — real websocket to the node (Wings): live output, ANSI stripped,
  command history persisted per server, reconnect with backoff
- **Files** — browse, open and edit text files, rename, new folder, delete,
  compress to `.zip` / `.tar.gz`, extract archives, multi-select bulk
  delete/zip, upload and download via signed URLs
- **Players** — whitelist, bans and ops from the server files; add/remove,
  ban/pardon, op/deop; online players from the console or mcsrvstat
- **Backups** — list, create, delete, lock/unlock, copy a signed download link
- **Schedules** — cron, tasks, next/last run and run-now
- **Network** — allocations, primary port, copy address, make primary
- **Startup** — read the startup command and edit egg variables
- **Databases** — list, create, rotate password, delete, copy credentials
- **Activity** — the server's audit log
- **Server details** — rename / re-describe the server from the app

## Getting a client API key

1. Open your panel in a browser and sign in.
2. **Pterodactyl:** avatar (top right) → **API Credentials** → **Create
   Credentials**. The key starts with `ptlc_`.
   **Hydrodactyl:** **Account → API Keys → Create API Key**. The key starts with
   `hydro_`.
3. Copy the key. It is shown once.

A client key has full access to your panel account. Store it like a password and
revoke it in the panel if the device is lost. The key is written to the platform
keystore (Keychain on iOS, Keystore on Android) and sent only to the panel URL
you configure.

## Run it

```bash
cd app
flutter pub get
flutter run                 # to a connected device or emulator
flutter build apk --debug   # Android
flutter build ios           # iOS, needs Xcode and a signing team
flutter test                # unit tests for parsing and formatting
```

Requires Flutter 3.44+ (Dart 3.12+). The Android build needs the Android SDK;
the iOS build needs Xcode with an Apple developer signing identity.

## Release signing (Android)

Without a signing key, `flutter build apk --release` uses the debug key. Such a
build cannot update an app installed from another machine or CI run.

Create a key once and keep a backup; a lost key cannot be replaced:

```bash
keytool -genkeypair -v -keystore app/android/release.jks \
  -alias pteropocket -keyalg RSA -keysize 2048 -validity 10000
```

For local builds, create `app/android/key.properties` (gitignored, like `*.jks`):

```properties
storeFile=release.jks
storePassword=...
keyAlias=pteropocket
keyPassword=...
```

`storeFile` is relative to `app/android/`. For GitHub releases, set these
repository secrets: `ANDROID_KEYSTORE_BASE64` (`base64 < release.jks`),
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`.

## How it talks to the panel

Every request is `Authorization: Bearer <client key>` against
`<panel>/api/client/...`.

Two things differ between Pterodactyl and Hydrodactyl, and the API layer handles
both:

- **Server list:** `GET /api/client` (paginated). `/api/client/servers` is not a
  route on either panel.
- **Daemon routes:** Pterodactyl serves them at
  `/api/client/servers/{uuid}/...`. Hydrodactyl serves them at
  `/api/client/servers/{daemonType}/{uuid}/...` and advertises
  `meta.daemonType` (`wings`, `elytra`, …) from the plain server endpoint.
  `api.dart` reads that once per server, caches it, and falls back to the plain
  path (and then `wings`) for forks.

The console is not HTTP:

1. `GET /api/client/servers[/{daemonType}]/{uuid}/websocket` → `{ token, socket }`
2. connect to `socket` with `Origin: <panel URL>` (Wings checks it), then
3. send `{"event":"auth","args":[token]}`
4. on `auth success`, send `send logs` and `send stats`, then listen for
   `console output`, `stats`, `status`, `daemon message`, and re-auth on
   `token expiring`

That handshake, and the event names, are the ones the panel's own client uses
(`resources/scripts/plugins/Websocket.ts` in the Pterodactyl and Hydrodactyl
repos).

## Layout

```
app/lib/
  main.dart              app shell, theme, routing between connect and servers
  theme.dart             palette, text styles, Material theme
  widgets.dart           shared UI: cards, meters, sparkline, status pills, buttons
  models.dart            API models with defensive JSON parsing
  api.dart               Pterodactyl / Hydrodactyl Client API wrapper
  minecraft_status.dart  optional mcsrvstat.us online-player lookup
  console_socket.dart    Wings websocket: auth, events, reconnect, stats
  app_state.dart         accounts, servers, live stats, polling
  storage.dart           keychain-backed account storage
  format.dart            bytes, uptime, dates, POSIX paths
  screens/               connect, servers, server tabs, settings
```

## Notes

- HTTPS only: Android blocks cleartext HTTP, so a plain-`http://` panel will not
  load. Put the panel behind TLS (or a VPN with a real cert).
- The console needs the node's websocket port reachable from the phone. If the
  panel proxies Wings on 443, that works too — the panel returns the socket URL.
- `flutter_secure_storage` has no Swift Package Manager support yet, which
  Flutter only warns about; it builds with CocoaPods.
- iOS is source-complete but has **not** been built here (this Mac has no Xcode).
