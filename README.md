<img src="docs/icon.png" width="96" alt="Ping logo">

# Ping

A macOS menu bar app for pinging teammates. You send an emoji, a short message or a GIF, and it rings on their Mac with a floating card until they click it. If they have a Focus on, the ping arrives silently instead, and you see "🌙 Focusing" next to their name.

v1 works on the **same network** (Bonjour, including peer-to-peer Wi-Fi). Internet pings are planned behind the same `PeerTransport` protocol.

## How it works

- **Discovery:** each app advertises `_pingapp._tcp` with a TXT record: `id`, `name`, `team` (a SHA-256 fingerprint of the team code, never the code itself), `status` (`available`/`focus`). You only see apps with the same team code.
- **Messages:** one JSON line over a short TCP connection, `ping` or `ack`. The sender's row moves through **Sending → Delivered → Queued 🌙 / Seen ✓**.
- **GIF search:** click **GIF** next to a teammate and search [KLIPY](https://klipy.com) (Tenor's API was shut down in June 2026). The ping carries a link, and each Mac loads the GIF straight from KLIPY, so both need internet and KLIPY sees their requests. It needs a free key from [partner.klipy.com](https://partner.klipy.com/): enter it under Settings, or set the `KLIPY_APP_KEY` repository secret to build it into releases (anyone can extract it from a public build). Test keys allow 100 requests an hour; ask KLIPY for production access to lift that. Leave ads off for the key.
- **Your own GIFs:** switch the picker to **Mine**. Fill the collection with **Add…** (choose files) or **Paste** (a copied `.gif` file or GIF image). The GIF travels inside the ping, so it needs no internet or third-party service. Limits: 5 MB, 2048 px per side, 600 frames. The collection keeps your 24 newest. The button is disabled for teammates on a version without GIF support.
- **Messages:** type under a teammate's name and press Return (280 characters). Nothing is stored: no history, nothing on disk. A message lives in memory until you dismiss it, and quitting Ping discards unread ones. It crosses the local network unencrypted, like everything else Ping sends.
- **Focus:** the app reads the system Focus through `INFocusStatusCenter`, polling every 5 s. There is also a manual **Do Not Disturb** switch. While focused, pings go to the inbox silently (the menu bar shows 🔔 + count) and the sender gets "Queued 🌙". If Focus starts mid-ring, the ringing stops and the pings move to the inbox.
- **Ringing:** the chosen system sound repeats until every ping is dismissed. As a safety net, the sound (not the card) stops after 10 minutes unanswered.

## Install

Download `Ping.dmg` from the latest GitHub release and drag Ping to Applications. Releases are signed with a self-signed certificate, not notarized by Apple, so macOS blocks the first launch. Clear the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/Ping.app
```

After that Ping updates itself. It checks automatically (switch it off under Settings) and shows **Update to x.y.z…** in the menu when there's a new version. Updates not signed with the release key are refused.

## Build & run

Requires macOS 14+, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer   # if xcode-select points at CommandLineTools
xcodebuild -project PingApp.xcodeproj -scheme PingApp -derivedDataPath build build
open build/Build/Products/Debug/Ping.app
```

Run the tests:

```sh
xcodebuild -project PingApp.xcodeproj -scheme PingApp -derivedDataPath build test
```

On first launch, macOS asks for **Local Network** access. Allow it, or teammates won't appear.

## Trying it on one Mac

`-profile <name>` gives an instance its own identity and settings, so several can run side by side:

```sh
APP=build/Build/Products/Debug/Ping.app
open -n $APP --args -profile alice -identity.name Alice -identity.teamCode demo
open -n $APP --args -profile bob   -identity.name Bob   -identity.teamCode demo
```

The `-identity.*` arguments skip onboarding for that launch. Without them, you set name and team code in the menu.

## Notes

- **Focus detection** may report "not available": macOS can require the Communication Notifications capability (a signed Apple developer team) for `INFocusStatusCenter`. The manual Do Not Disturb switch always works. Settings shows which mode is active.
- **Signing:** local builds are ad-hoc signed (`CODE_SIGN_IDENTITY = -`) and don't update themselves. Releases are signed as below.
- **Security:** traffic is plain TCP on the local network, and the team code only scopes who you see. TLS-PSK derived from the team code is a planned follow-up.

## Releasing

Every push to `main` publishes a release (`.github/workflows/release.yml`): it runs the tests, then `scripts/release.sh`, and attaches `Ping.dmg` (first installs), `Ping-<version>.zip` (what updates download) and `appcast.xml` (the update feed). The version is the latest `v*` tag with the patch number bumped, or `MARKETING_VERSION` in `project.yml` when there is no tag. The repository must be public, or installed apps can't download updates.

### Signing keys, once

```sh
scripts/setup-signing.sh
```

It creates a self-signed code-signing certificate and a Sparkle key in `~/.ping-signing`, and prints the `gh secret set` commands that give them to GitHub Actions (`SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD`, `SPARKLE_PRIVATE_KEY`). The Sparkle public key goes in `project.yml` as `SUPublicEDKey`.

**Back up `~/.ping-signing`.** If it's lost, installed copies can never update again.

To build the release files locally: `scripts/release.sh 0.1.0`. They land in `dist/`.

## Logo and landing page

The logo is `assets/logo.svg` (menu bar glyph: `assets/menubar.svg`). After changing either, run `swift scripts/make-icons.swift`. The one-page product site is `docs/index.html`.

## Layout

```
PingApp/App          entry point, AppModel (state + wiring)
PingApp/Model        Identity, Peer/Ping, wire protocol + line framing, GIF checks + collection
PingApp/Networking   PeerTransport protocol, BonjourTransport
PingApp/Focus        FocusMonitor (INFocusStatusCenter)
PingApp/Alerts       Ringer, floating incoming-ping panel
PingApp/Views        menu UI
PingAppTests         protocol, identity, and AppModel behaviour (with fakes)
```
