# Terminal Harbor Mobile

Flutter client for remote workspace control of [Terminal Harbor](https://github.com/g150446/terminal-harbor).

## Features

- Pair with the desktop app by scanning a **QR code** (or paste `harbor://pair?...`)
- Keep multiple paired desktops and choose which one to connect to
- List Harbor workspaces and agent activity
- Create, switch, and close workspaces
- List, create, switch, and close tabs within a workspace
- **Mirror the active pane's screen** (plain text, 500-line live tail polled
  every second; scrolling up loads deeper history)
- Send instruction text to the workspace’s active pane (for AI agents) — Send
  also delivers a real Enter key event, and the result appears in the mirrored
  screen
- Send allowlisted keys: Up, Down, ESC, ^C, Space, Tab, and Shift+Tab

## Requirements

- Flutter 3.22+ (Dart 3)
- Android device/emulator **or** iOS simulator/device
- Terminal Harbor desktop reachable over **Tailscale or the same LAN**, with
  mobile pairing enabled

## Pairing URI

```
harbor://pair?v=1&host=<lan-ip>&port=7780&tls=0&token=<one-time>
```

1. On desktop: open the Harbor sidebar → **Pair mobile**
2. On phone: scan the QR (or use Manual and paste the URI)
3. The app exchanges the one-time token for a device token stored in secure storage

## Paired devices

- The app always opens on **Paired devices** and does not contact every saved
  desktop at startup.
- Tap a desktop to check its session and load its workspaces. Use **Add device**
  to retain another pairing.
- The primary label is the Mac computer name and the secondary label is its
  network host name. Descriptive names require a desktop build whose
  `/v1/session` response includes `device_name`; older builds fall back to the
  host name or address.
- **Switch device** returns from Workspaces to the list without deleting the
  token. **Remove** in a device's menu deletes only that pairing from the phone.
- Removing a pairing does not delete the corresponding record from the desktop
  bridge. Remove it there with **Pairing ▸ Paired Devices…**.

## Develop

```sh
export PATH="$PATH:$HOME/flutter/bin"   # if needed
flutter pub get
flutter test
flutter run
```

When changing the session or pairing contract, build and restart the desktop
`wezterm-gui` before validating the mobile app. See
[`docs/development.md`](docs/development.md) for storage migration, compatibility,
testing, and troubleshooting notes.

Maintenance, release, security, incident response, and rollback procedures are
documented in [`docs/operations.md`](docs/operations.md).

### Android Wi‑Fi debugging

With the phone on USB once (same Wi‑Fi as the Mac):

```sh
./scripts/adb-wifi.sh          # enable + connect
./scripts/adb-wifi.sh status
./scripts/adb-wifi.sh off      # disconnect Wi‑Fi adb
```

Then unplug USB and run `flutter run` against the `ip:5555` device.

API contract: [`openapi/harbor-mobile.yaml`](openapi/harbor-mobile.yaml)

## Architecture

```
Phone (Flutter)  --HTTP JSON-->  harbor-mobile-bridge (in wezterm-gui)
                                      |
                                      v
                               Harbor workspaces / mux panes
```

The mobile app does **not** speak the WezTerm binary mux protocol.
