# Terminal Harbor Mobile

Flutter client for remote workspace control of [Terminal Harbor](https://github.com/g150446/terminal-harbor).

## Features

- Pair with the desktop app by scanning a **QR code** (or paste `harbor://pair?...`)
- List Harbor workspaces and agent activity
- Switch the active workspace
- **Mirror the active pane's screen** (plain text, last 60 lines, polled every second)
- Send instruction text to the workspace’s active pane (for AI agents) — Send
  also delivers a real Enter key event, and the result appears in the mirrored
  screen

## Requirements

- Flutter 3.22+ (Dart 3)
- Android device/emulator **or** iOS simulator/device
- Terminal Harbor desktop on the **same LAN**, with mobile pairing enabled

## Pairing URI

```
harbor://pair?v=1&host=<lan-ip>&port=7780&tls=0&token=<one-time>
```

1. On desktop: open the Harbor sidebar → **Pair mobile**
2. On phone: scan the QR (or use Manual and paste the URI)
3. The app exchanges the one-time token for a device token stored in secure storage

## Develop

```sh
export PATH="$PATH:$HOME/flutter/bin"   # if needed
flutter pub get
flutter test
flutter run
```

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
