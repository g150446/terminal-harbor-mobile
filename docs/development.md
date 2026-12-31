# Development

Handoff notes for working on this app (build, deploy to the test device,
and the non-obvious implementation decisions).

## Environment (this machine)

| Tool | Path / value |
|---|---|
| Flutter | `/Users/example/flutter/bin` (add to `PATH`) |
| adb | `/Users/example/Library/Android/sdk/platform-tools/adb` |
| Android NDK | `28.2.13676358` (was manually extracted after curl timeouts) |
| Test device | motorola razr 50s (arm64); resolve the current Wi-Fi or Tailscale ADB address with `adb devices -l` |
| Mac (bridge host) | Resolve from the pair URI; reachable over Tailscale or the same LAN |
| Package id | `ai.terminalharbor.terminal_harbor_mobile` |

The bridge listens on port 7780. The phone reaches it through a saved Tailscale
endpoint or the same LAN; mDNS can recover a changed LAN address.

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
flutter build apk --release --target-platform android-arm64 --split-per-abi
adb devices -l
adb -s <device-ip>:5555 install -r \
  build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
adb -s <device-ip>:5555 shell monkey -p ai.terminalharbor.terminal_harbor_mobile \
  -c android.intent.category.LAUNCHER 1
```

## Testing speech input

Speech uses the `ai.terminalharbor/speech` method channel and requires a real
Android recognition service for end-to-end testing. Unit and widget tests mock
the channel. On a device, confirm that the first tap requests microphone
permission, the icon changes to Stop while listening, a second tap stops
recognition, and the final transcript appears in the instruction field without
being sent. Test an identifier visible in the terminal and a filename within
three levels of the workspace root to exercise contextual biasing.

The complete language, API, deployment, and troubleshooting notes are in
[`speech-input.md`](speech-input.md).

The desktop side must run a freshly built `wezterm-gui`
(`cargo build -p wezterm-gui` in the terminal-harbor repo) or the bridge
will lack the newest session fields. Deploy/restart the desktop first, then
install the mobile APK when changing the shared API contract.

## Implementation notes

### Android volume-key text scaling

`MainActivity` consumes Volume Up and Volume Down while the app is in the
foreground, changes an app-specific multiplier in 0.1 steps from 0.8 through
1.6, and persists it in Android `SharedPreferences`. It publishes changes over
the `ai.terminalharbor/text_scale` method channel. Flutter multiplies the
existing `MediaQuery.textScaler`, preserving the user's Android accessibility
scale rather than replacing it. Both key-down and key-up events are consumed so
the same press does not alter media volume. Other hardware keys pass through.

### Screen mirror (`workspace_detail_screen.dart`)

- Depth is split in two. `Timer.periodic(1s)` polls a 500-line live tail via
  `HarborAppState.fetchScreen`, which deliberately does **not** toggle `busy`
  so polling never disables the Send button. Scrolling more than 120px above
  the bottom pauses that timer and loads a 17500-line window once.
- Keep the split. A full-screen program emits many wrapped rows per message, so
  reaching real history needs a window far too large to re-send every second;
  polling it at 1Hz would cost roughly a megabyte per second on the pane of an
  AI coding agent. The desktop accepts at most 20000 lines.
- The deep window matches `scrollback_lines` in
  `~/.config/wezterm/wezterm.lua` (17500, five times the built-in default) so
  the whole desktop buffer is reachable. Raise both together.
- Pausing the poll while the reader is scrolled up also keeps the text still:
  the mirror is a rolling "last N rows" window, so an active pane otherwise
  slides content out from under the reader on every poll.
- The deep fetch only adds older rows above the current view, so it restores
  the distance to the bottom rather than a pixel offset, leaving the reader on
  the same line. The bridge drops blank rows at both ends, so the payload
  tracks real output rather than the requested row count.
- Plain `text` plus palette-resolved color `runs` in a monospace font; the
  default foreground follows the Mac pane palette (`#b2b2b2` unless the user
  set a color scheme). Older desktops without `runs` stay `#E6E6E6` on black.
  Auto-scrolls to the bottom only when the user is within 120px of the bottom.
- After sending an instruction, refresh once more after a 300ms delay so the
  echoed command appears immediately.
- An empty instruction is intentional: it sends no pasted text but keeps
  `submit: true`, producing a real Enter key event. The Up, Down, ESC, ^C,
  SPC, Tab, and ⇧⇥ controls use `POST /v1/workspaces/{id}/key`; do not emulate them
  with escape-sequence text. The bridge maps `escape` and `ctrl-c` to real key
  events (Escape as the raw byte, Ctrl-C as `c` with the CTRL modifier), `space`
  to a space character, `tab` to Tab with no modifiers, and `shift-tab` to Tab
  with SHIFT, so the active keyboard protocol encodes them correctly.
  `HarborTerminalKey` also lists `backspace` (API 1.14.0) to match the shared
  contract; no mobile control sends it.
- The outlined send icon uses the existing instruction endpoint with
  `submit: false`; it is disabled for empty input. The return icon uses
  `submit: true` and remains enabled for empty input. These controls intentionally
  use symbols without long-press tooltips.
- Keep the text field at a fixed two-line height on its own full-width row. The
  navigation and send icons belong on the action row below it so adding controls
  never squeezes the input area on narrow phones. Key buttons wrap; send stays
  on the right.
- Preserve the action order: Up, Down, ESC, ^C, SPC, Tab, ⇧⇥, microphone, text-only
  send, then Enter-send. The microphone belongs immediately to the right of the
  control keys.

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

### Remote workspace creation

`WorkspaceListScreen` exposes **New workspace** and calls
`HarborAppState.createWorkspace`, which sends `POST /v1/workspaces` and then
refreshes the list. The optional value is a desktop path, not an Android path.
The desktop owns path validation, persistence, mux workspace creation, and GUI
activation.

Do not replace the dialog's `TextFormField.initialValue` with a short-lived
controller that is disposed as soon as `showDialog` returns. Flutter can still
build the closing route during its reverse animation. The regression is covered
in `test/widget_test.dart`.

### Tab and workspace lifecycle

`WorkspaceDetailScreen` loads `HarborTab` records and exposes create, activate,
and close actions. Tab and workspace closing always require a mobile confirmation;
the bridge independently requires `confirm: true`. The bridge refuses to close
the final tab through the tab endpoint so a whole-workspace termination remains
an explicit, separately worded action.

Tab creation returns `202` because mux spawning is asynchronous. Mobile waits
briefly, refreshes workspaces, and then reloads tabs. Avoid assuming the new tab
exists in the immediate response body. Screen polling targets the workspace's
active tab and is paused while the workspace itself is being closed.

### State management

Single `ChangeNotifier` (`HarborAppState`) with `provider`; screens are
phase-driven (`deviceList` / `pairing` / `connecting` / `ready`), and only the
workspace detail screen is pushed with `Navigator`. Bootstrap reads local
secure storage only; network access starts after the user selects a device.
`HarborApiClient` takes an injectable `http.Client` for tests.

### Pairing

QR scan (`mobile_scanner`) or manual paste of `harbor://pair?...`. The
desktop opens the QR as a PNG in the image viewer and copies the URI to the
clipboard when **Pair mobile** is clicked — text-cell QR codes are too
distorted to scan, so no in-terminal QR exists anymore.

### Multiple paired devices and secure storage

- `PairedDevice` owns the local ID, stable server/client IDs, HMAC secret,
  typed endpoints, last successful endpoint, LAN-fallback consent, and display
  names. `HarborCredentials` remains the minimal active API credential.
- `CredentialStore` serializes all records under
  `harbor_paired_devices_v2` in `flutter_secure_storage`.
- The legacy scalar keys migrate through the v1 record shape to v2. Old values
  are deleted only after the v2 write is read back and verified. Keep both
  migration paths until upgrades from all deployed older versions are no longer
  supported.
- `server_id` is the primary deduplication key. URL deduplication remains only
  for records that have no server ID.
- Never log the encoded list, `device_token`, HMAC secret, pair URI, or QR.
  Names and endpoints may be useful diagnostics but still reveal topology.

### Endpoint selection and discovery

Connection attempts prefer saved Tailscale HTTPS/direct endpoints, then the
last successful LAN endpoint. If those fail and the record has a `server_id`,
Bonjour discovery runs for five seconds for `_terminal-harbor._tcp`. Remaining
saved LAN endpoints are tried last. LAN use requires recorded user consent.

Every HMAC endpoint is checked with signed `/v1/identity`; its `server_id` must
match the saved record before session data is accepted. Do not weaken this to a
host-name or IP comparison. Legacy Bearer records are upgraded in place after a
session response supplies server/client IDs.

Code ownership is split as follows:

| File | Responsibility |
|---|---|
| `lib/core/storage/credentials.dart` | Record schema, v1/v2 migration, endpoint ordering, and identity deduplication |
| `lib/core/app_state.dart` | Device-list phases, endpoint fallback, and connection lifecycle |
| `lib/core/api/client.dart` | Pairing, HMAC request/response verification, and legacy Bearer compatibility |
| `lib/core/discovery/harbor_discovery.dart` | Bounded Bonjour discovery by stable server ID |
| `lib/features/devices/paired_device_list_screen.dart` | User-facing list and local removal |

### Desktop session metadata

Updated desktop builds return stable identity, authentication capabilities, and
current endpoints from `GET /v1/session` in addition to display metadata:

```json
{
  "ok": true,
  "version": "1.0.0",
  "device_name": "Example MacBook Air",
  "host_name": "example-macbook-air.local",
  "server_id": "<uuid>",
  "client_id": "<uuid>",
  "auth_versions": ["hmac-sha256-v1"],
  "endpoints": [
    {"kind": "tailscale_direct", "url": "http://<tailscale-ip>:7780"},
    {"kind": "lan", "url": "http://<lan-ip>:7780"}
  ]
}
```

On macOS, `device_name` comes from `/usr/sbin/scutil --get ComputerName` and
falls back to `host_name`. The mobile parser must continue accepting responses
without `device_name` so an older desktop remains usable.

### Tests and release checks

Run before deploying:

```sh
flutter analyze
flutter test
flutter build apk --debug
```

The tests cover multi-record persistence, verified v1/v2 migration, stable-ID
deduplication, HMAC response verification, session compatibility, endpoint
ordering, no-network bootstrap, successful/failed selection, and device/host
labels. In the desktop repo also run:

```sh
cargo test -p wezterm-gui harbor_mobile::tests
```

For an end-to-end check, retain two pairings, restart the app, verify the list
appears without contacting either Mac, connect to each Mac, switch back without
losing either token, and remove only one record.

### Troubleshooting

- **Only an IP address is shown:** select the device once to refresh session
  metadata. If it remains an IP, rebuild and restart the desktop bridge with
  `device_name` support.
- **Selection returns to the device list:** the pairing is intentionally kept.
  Check Tailscale/LAN reachability, port 7780, bridge discovery, clock skew, and
  credential validity before removing/re-pairing.
- **An old pairing reappears after upgrade:** inspect migration behavior for
  the scalar keys, `harbor_paired_devices_v1`, and
  `harbor_paired_devices_v2`; do not print secret values.
- **Removed phones remain counted on desktop:** mobile removal is local-only.
  There is no bridge revoke API yet; clear desktop bridge state only as an
  explicit administrative action.
- **A full mobile reset is required:** clearing app storage from Android
  settings (or `adb shell pm clear ai.terminalharbor.terminal_harbor_mobile`)
  permanently removes every locally stored pairing and requires re-pairing.
