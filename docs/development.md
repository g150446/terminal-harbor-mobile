# Development

Handoff notes for working on this app (build, deploy to the test device,
and the non-obvious implementation decisions).

## Environment (this machine)

| Tool | Path / value |
|---|---|
| Flutter | `/Users/example/flutter/bin` (add to `PATH`) |
| adb | `/Users/example/Library/Android/sdk/platform-tools/adb` |
| Android NDK | `28.2.13676358` (was manually extracted after curl timeouts) |
| Test device | motorola razr 50s, WiFi ADB `192.0.2.151:5555` |
| Mac (bridge host) | `192.0.2.145`, same LAN |
| Package id | `ai.terminalharbor.terminal_harbor_mobile` |

The Mac and phone must be on the same LAN; the bridge listens on port 7780.

## WiFi ADB helper

```sh
scripts/adb-wifi.sh on      # score interface IPs (excludes cellular/CGNAT), connect
scripts/adb-wifi.sh status
scripts/adb-wifi.sh off
```

## Common commands

```sh
export PATH="/Users/example/flutter/bin:$PATH"
flutter analyze
flutter test
flutter build apk --debug
adb -s 192.0.2.151:5555 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s 192.0.2.151:5555 shell monkey -p ai.terminalharbor.terminal_harbor_mobile \
  -c android.intent.category.LAUNCHER 1
```

The desktop side must run a freshly built `wezterm-gui`
(`cargo build -p wezterm-gui` in the terminal-harbor repo) or the bridge
will lack the newest endpoints.

## Implementation notes

### Screen mirror (`workspace_detail_screen.dart`)

- `Timer.periodic(1s)` polls `GET /v1/workspaces/{id}/screen?lines=60` via
  `HarborAppState.fetchScreen`, which deliberately does **not** toggle
  `busy` so polling never disables the Send button.
- Plain text in a monospace font on a black background; auto-scrolls to the
  bottom only when the user is within 120px of the bottom.
- After sending an instruction, refresh once more after a 300ms delay so the
  echoed command appears immediately.

### Enter-to-send and Japanese IME

`onSubmitted` alone is unreliable: Japanese IMEs (Gboard etc.) consume Enter
to confirm composition and may never dispatch the editor action. The input
field is therefore wrapped in `Focus(onKeyEvent:)` that intercepts
Enter / numpad-Enter `KeyDownEvent`s:

- while `_controller.value.composing` is valid and not collapsed → `ignored`
  (1st Enter confirms the conversion);
- otherwise → send and `handled`.

`textInputAction` is `TextInputAction.done` (reliably delivered by Gboard in
Japanese mode) and `onSubmitted` is kept as a fallback path.

### State management

Single `ChangeNotifier` (`HarborAppState`) with `provider`; screens are
phase-driven (`loading` / `needsPairing` / `ready`), only the detail screen
is pushed with `Navigator`. `HarborApiClient` takes an injectable
`http.Client` for tests.

### Pairing

QR scan (`mobile_scanner`) or manual paste of `harbor://pair?...`. The
desktop opens the QR as a PNG in the image viewer and copies the URI to the
clipboard when **Pair mobile** is clicked — text-cell QR codes are too
distorted to scan, so no in-terminal QR exists anymore.
