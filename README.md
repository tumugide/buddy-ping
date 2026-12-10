# Ping

A macOS menu bar app for pinging teammates. You send an emoji or a GIF, and it rings on their Mac with a floating card until they click it. If they have a Focus on, the ping arrives silently instead, and you see "🌙 Focusing" next to their name.

v1 works on the **same network** (Bonjour, including peer-to-peer Wi-Fi). Internet pings are planned behind the same `PeerTransport` protocol.

## How it works

- **Discovery:** each app advertises `_pingapp._tcp` with a TXT record: `id`, `name`, `team` (a SHA-256 fingerprint of the team code, never the code itself), `status` (`available`/`focus`). You only see apps with the same team code.
- **Messages:** one JSON line over a short TCP connection, `ping` or `ack`. The sender's row moves through **Sending → Delivered → Queued 🌙 / Seen ✓**.
- **GIFs:** click **GIF** next to a teammate, then pick one from your collection to send it. Fill the collection with **Add…** (choose files) or **Paste** (a copied `.gif` file or GIF image). The GIF travels inside the ping, so it needs no internet or third-party service. Limits: 5 MB, 2048 px per side, 600 frames. The collection keeps your 24 newest. The button is disabled for teammates on a version without GIF support.
- **Focus:** the app reads the system Focus through `INFocusStatusCenter`, polling every 5 s. There is also a manual **Do Not Disturb** switch. While focused, pings go to the inbox silently (the menu bar shows 🔔 + count) and the sender gets "Queued 🌙". If Focus starts mid-ring, the ringing stops and the pings move to the inbox.
- **Ringing:** the chosen system sound repeats until every ping is dismissed. As a safety net, the sound (not the card) stops after 10 minutes unanswered.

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
- **Signing:** the project is ad-hoc signed (`CODE_SIGN_IDENTITY = -`) for local use. To share builds, set your team in `project.yml` and notarize.
- **Security:** traffic is plain TCP on the local network, and the team code only scopes who you see. TLS-PSK derived from the team code is a planned follow-up.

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
