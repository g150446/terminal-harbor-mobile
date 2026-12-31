# Operations and Maintenance

Runbook for maintaining, validating, distributing, and troubleshooting Terminal
Harbor Mobile. Development internals are documented separately in
[`development.md`](development.md); the API contract is
[`../openapi/harbor-mobile.yaml`](../openapi/harbor-mobile.yaml).

## Service boundary

The mobile app is a LAN client, not a standalone service. A usable installation
depends on all of the following:

- a compatible Terminal Harbor desktop build running `wezterm-gui`;
- the desktop mobile bridge listening on TCP port `7780`;
- the phone and desktop being able to reach each other over Tailscale or LAN;
- mDNS/Bonjour being available when a saved LAN address has changed;
- a valid HMAC pairing secret created from a one-time pairing URI.

The app does not discover desktops automatically and makes no network requests
at startup. It contacts a desktop only after the user selects a saved pairing.
The desktop implementation and its persisted device records live in the
`terminal-harbor` repository, so API changes must be coordinated across both
repositories.

## Workspace speech input

The first microphone tap requests `RECORD_AUDIO`; denial is non-fatal and can be
reversed in Android system settings. Android uses the configured system
recognition service, which may process audio remotely. Android recognition
requests restart after each utterance or recoverable silence boundary until the
user taps Stop. Each result is inserted at the text cursor and never presses
Enter automatically. The primary language follows the device; Android 14+
allows automatic switching between Japanese and English. If contextual terms
are stale, verify the selected workspace and active tab, then retry. The Mac
scans only three directory levels and 160 terminal lines; speech hints and
recognized text must not be added to production logs. The speech endpoint
requires desktop API version 1.3.0 or newer. See
[`speech-input.md`](speech-input.md) for the complete runbook.

## Security and data handling

- Pairing records are stored with `flutter_secure_storage` under
  `harbor_paired_devices_v2`. Each record contains server/client IDs, typed
  endpoints, and an HMAC secret.
- Treat pairing URIs, HMAC secrets, legacy bearer tokens, secure-storage dumps, QR codes, and desktop
  `mobile-devices.json` contents as secrets. Never add them to issues, logs,
  screenshots, fixtures, or commits.
- LAN HTTP signs requests and responses but does not encrypt their contents.
  Prefer Tailscale HTTPS, use LAN only on a trusted network, and never expose
  port `7780` to the internet.
- Removing a device in the app deletes only the phone's local record. The
  bridge has no revoke endpoint, so after a suspected token compromise remove
  the phone on the desktop with **Pairing ▸ Paired Devices…**, then pair again.
- Clearing app data permanently deletes every local pairing. There is no
  supported backup/export path for tokens; recovery is to pair again.

## Compatibility and deployment order

`GET /v1/session` must return `version` and may return `device_name` and
`host_name`. Mobile accepts an absent `device_name` for older desktop builds.
When changing pairing, session, authorization, workspace, screen, or instruction
behavior:

1. Update the OpenAPI document and both implementations together.
2. Run the desktop bridge tests.
3. Build and restart the new desktop `wezterm-gui`.
4. Build and install the mobile app.
5. Perform the end-to-end checks below with both an existing pairing and a new
   pairing.

Deploying the desktop first preserves the mobile client's compatibility path
and avoids validating against a stale bridge process.

## Routine validation

From this repository:

```sh
export PATH="/Users/example/flutter/bin:$PATH"
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

From the desktop repository:

```sh
cargo test -p wezterm-gui harbor_mobile::tests
```

Before handing a build to a user, test the following on a physical phone and a
desktop reachable over Tailscale or the same LAN:

1. Start with two saved pairings and restart the app. Confirm that the paired
   device list appears without connecting to either desktop.
2. Select each desktop and confirm its computer name, host name, and workspaces.
3. Press Volume Up and Volume Down while the app is foregrounded. Confirm all
   app text grows and shrinks without changing media volume, then restart the
   app and confirm the chosen size persists. Confirm scaling stops at 80% and
   160% without layout exceptions.
4. Switch workspaces, view the mirrored screen, and send an instruction. Confirm
   that Enter is delivered and the resulting output appears. Produce more than
   60 lines of harmless output and confirm that scrolling upward reaches well
   past one screen of history. Scrolling up must never reach a blank black
   region before the oldest output.
5. With the instruction field empty, tap the return icon and confirm that the
   terminal receives Enter. Tap the Up and Down controls and confirm that shell
   history or the active interactive application moves in both directions. Start
   a long-running command (for example `sleep 30`), tap `^C`, and confirm it is
   interrupted; open an editor such as `vi`, tap `ESC`, and confirm it leaves
   insert mode.
6. Enter a harmless partial command and tap the outlined send icon. Confirm the
   text appears at the terminal cursor without executing. Confirm this icon is
   disabled when the Android input field is empty.
7. Stop one desktop bridge and select it. Confirm that the app returns to the
   device list, shows an error, and keeps the pairing for retry.
8. Use **Switch device** and confirm that no pairing is deleted.
9. Remove one device and confirm that the other pairing remains usable.
10. Pair the same bridge URL again and confirm that it updates the existing entry
   rather than creating a duplicate.
11. From the workspace list, create one workspace with the prefilled current
   desktop directory and another with an explicit existing absolute path. Confirm
   that Terminal Harbor activates each workspace and the mobile list refreshes.
   Rows should show the activity glyph and live directory basename, matching the
   Mac sidebar, not the creation-time workspace name or a shell process such as
   `zsh`.
12. Open a workspace whose Mac pane has colored output. Confirm the Android
   mirror uses the same default grey and ANSI colors, not a flat near-white.
13. Open and cancel the **New workspace** dialog. Confirm that the dialog closes
   without a Flutter red error screen. Submit a relative or missing path and
   confirm that the app shows a recoverable error without leaving the list.
14. In one disposable workspace, create a second tab, switch between both tabs,
    close the non-final tab, and confirm the final-tab close control is disabled.
15. Close the disposable workspace from Android. Confirm the warning mentions
    all tabs and processes, the workspace disappears, and another workspace is
    activated when available.

## Remote terminal input controls

The instruction field occupies a full-width, fixed two-line row. A separate
action row below it contains Up, Down, ESC, ^C, SPC, Tab, ⇧⇥, microphone, text-only send, and
Enter-send in that order. Do not move these controls back beside the field
because that makes text editing impractical on narrow phones. Extra keys wrap
instead of shrinking the field.

| Symbol | Request and behavior |
|---|---|
| `↑` | `POST /v1/workspaces/{id}/key` with `{"key":"up"}` |
| `↓` | `POST /v1/workspaces/{id}/key` with `{"key":"down"}` |
| `ESC` | `POST /v1/workspaces/{id}/key` with `{"key":"escape"}` |
| `^C` | `POST /v1/workspaces/{id}/key` with `{"key":"ctrl-c"}` |
| `SPC` | `POST /v1/workspaces/{id}/key` with `{"key":"space"}` |
| `Tab` | `POST /v1/workspaces/{id}/key` with `{"key":"tab"}` |
| `⇧⇥` | `POST /v1/workspaces/{id}/key` with `{"key":"shift-tab"}` |
| `➤` | Instruction request with `submit:false`; sends text without Enter and is disabled for blank input |
| `↵` | Instruction request with `submit:true`; sends text followed by Enter, or Enter alone for blank input |

The ESC, ^C, SPC, Tab, and ⇧⇥ buttons show tooltips; the pure-symbol buttons intentionally have
no long-press tooltip. Keep widget tests for vertical field/action-row ordering,
blank-input enablement, and both submit values when changing this area. Up and
Down require desktop API version 1.2.0 or newer; ESC and ^C require the desktop
API revision that accepts those key names; SPC and ⇧⇥ require API 1.4.0; Tab
requires API 1.5.0 (see the mapping in
`wezterm-gui/src/harbor_mobile.rs`). The two instruction modes use the existing
instruction endpoint.

## Android volume-key text scaling

While Terminal Harbor is foregrounded, Volume Up and Volume Down adjust an
app-specific text multiplier by 10 percentage points. The supported range is
80% through 160%. The multiplier applies to all Flutter text on top of the
phone's accessibility text scale; it does not replace the Android setting.
Both key actions are consumed and must not change media volume.

Android persists the multiplier in the private `terminal_harbor_display`
preferences under `text_scale`; reinstalling with `adb install -r` preserves it.
To restore exactly 100% without inspecting private storage, press Volume Down
at least eight times to reach the 80% floor, then press Volume Up twice. Do not
clear app data just to reset text size: that also deletes locally stored pairing
credentials and requires pairing every desktop again.

## Remote workspace creation

`POST /v1/workspaces` creates and requests activation of a desktop workspace.
The JSON body may contain `root`, which must be an existing absolute directory
on the desktop. If `root` is absent or blank, the bridge uses the selected
workspace root and then the desktop home directory as a fallback. A successful
response is `201` with the created workspace record.

This endpoint changes the shared mobile/desktop contract. Deploy and restart
the desktop GUI before installing the mobile build; merely replacing the app
bundle leaves the old bridge process listening on port `7780`. After restart,
verify the listener PID changed and exercise creation through an existing HMAC
pairing. Do not include requested paths, signed headers, pairing URIs, or bridge
state in public diagnostics.

The create dialog deliberately uses `TextFormField.initialValue` rather than a
manually disposed `TextEditingController`. A dialog route can render frames
during its closing animation after `showDialog` completes; disposing its input
controller immediately caused a full-screen Flutter error. Keep the widget test
`closing the new workspace dialog keeps input valid` when changing this flow.

## Remote tab and workspace lifecycle

The tab-management sheet uses these authenticated endpoints:

- `GET /v1/workspaces/{id}/tabs` lists tab IDs, titles, pane counts, and active
  state;
- `POST /v1/workspaces/{id}/tabs` queues creation and activation of a new tab;
- `POST /v1/workspaces/{id}/tabs/{tabId}/activate` selects a tab;
- `DELETE /v1/workspaces/{id}/tabs/{tabId}` terminates every pane in that tab;
- `DELETE /v1/workspaces/{id}` removes the registry entry and terminates every
  tab and pane in the workspace.

Both DELETE requests require `{"confirm":true}` in addition to HMAC or legacy
authorization. Android must also show a user confirmation describing process
termination. Closing the last tab through the tab endpoint returns `409`; the
operator must use the explicit workspace-close action instead. Treat these as
irreversible runtime operations: terminal processes and unsaved in-terminal
state cannot be recovered by reinstalling the mobile app.

## Build and distribution status

The application version is controlled by `version` in `pubspec.yaml` as
`<versionName>+<versionCode>`. Increment both appropriately before distributing
an update; Android upgrades require a higher `versionCode`.

For internal Android validation, prefer an ABI-specific artifact. The universal
debug APK is substantially larger and can appear to hang while being streamed
over a remote ADB connection:

```sh
adb devices -l
flutter build apk --release --target-platform android-arm64 --split-per-abi
adb -s <device-ip>:5555 install -r \
  build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
adb -s <device-ip>:5555 shell dumpsys package \
  ai.terminalharbor.terminal_harbor_mobile
```

Use `adb shell getprop ro.product.cpu.abi` before selecting an ABI for a device
other than the current arm64 test phone. `install -r` preserves application data
when the package ID, signing key, and version rules are compatible. Do not
uninstall or clear data as a routine deployment step because that deletes every
saved pairing.

The helper `scripts/adb-wifi.sh` can enable, inspect, and disable local Wi-Fi
ADB. An ADB serial in the `100.64.0.0/10` range may instead be a Tailscale
address; confirm with `adb shell ip -o -f inet addr show` (`tun0` is typically
Tailscale). Tailscale ADB remains usable when the phone has no Wi-Fi interface,
but transfer speed can be much lower than a local connection. A streamed install
of the roughly 90 MB arm64 debug APK can produce no progress output and take
close to 20 minutes. Do not cancel it solely because the command is quiet; wait
for `Success` or an explicit error, then verify `versionCode`, `versionName`, and
`primaryCpuAbi` with `dumpsys package`. Prefer USB or local-LAN ADB when rapid
deployment is required.

Current debug builds warn that `mobile_scanner` still applies the Kotlin Gradle
Plugin instead of Flutter's newer built-in Kotlin support. The build succeeds
today, but future Flutter versions are expected to reject that integration.
Before upgrading Flutter, check `mobile_scanner` release notes, run
`flutter pub outdated`, and verify an APK build; upgrade the plugin or complete
Flutter's Kotlin migration before adopting an incompatible SDK.

> **Release blocker:** `android/app/build.gradle.kts` currently signs the
> `release` build with the debug key. There is also no repository CI workflow or
> documented App Store/Play Store signing setup. Do not treat a release-mode
> artifact as production-ready until managed signing, protected credentials,
> repeatable CI, and store-specific release procedures are configured. iOS
> distribution likewise requires an explicitly managed Apple signing and
> provisioning process.

The ABI-specific release command above is therefore for trusted internal
deployment only. Before any external distribution, replace debug signing with a
managed release key and verify upgrade behavior from the last distributed
version.

## Coordinated desktop deployment

The bridge runs inside `wezterm-gui`; replacing the app bundle on disk does not
replace an already-running process. After installing a compatible desktop
release, fully quit and relaunch Terminal Harbor or use its supported GUI
restart command. A macOS reboot is not required. Changes limited to the mobile
bridge do not require discarding terminal sessions because the bridge is not in
`wezterm-mux-server`, but a release that also changes mux behavior must follow
the desktop repository's full-restart guidance.

After restart, verify that the new GUI owns port `7780`, then connect from one
existing HMAC pairing and one newly generated QR. A saved device tries
Tailscale endpoints first, then its last successful LAN endpoint, bounded mDNS
rediscovery for the matching `server_id`, and finally remaining saved LAN
endpoints. Never accept a discovered endpoint solely by name or address: the
signed `/v1/identity` response must match the saved `server_id`.

## Release checklist

1. Confirm the intended desktop compatibility range and update the OpenAPI
   contract and documentation.
2. Update `pubspec.yaml` version/build number and user-visible release notes.
3. Run all routine validation and physical-device checks.
4. Confirm no token, pairing URI, private host address, signing file, or local
   machine artifact is present in `git diff`.
5. Build the artifact using the approved signing process. Record the commit,
   version, build number, Flutter version, and artifact checksum with the
   release.
6. Install the exact artifact on a clean or reset test device and verify new
   pairing, legacy credential migration when applicable, upgrade behavior, and
   removal behavior.
7. Roll out to a small test group before broad distribution and retain the
   previous known-good source revision and artifact.

## Incident triage

Collect only non-secret diagnostics: app version/build number, phone OS and
model, desktop commit/version, whether both devices are on the same LAN, the
time of failure, the visible error text, and the affected endpoint/status code
if available. Redact tokens, QR codes, pairing URIs, and private addresses when
sharing reports outside the trusted maintenance team.

| Symptom | Checks and recovery |
|---|---|
| Device list does not load | Restart the app. If secure storage is corrupt and no pairing can be recovered, clear app data and pair again. This deletes all local pairings. |
| Only an IP address is displayed | Select the device to refresh session metadata. If unchanged, restart a desktop build that supports `device_name`. |
| Selection returns to the list | Confirm LAN reachability, desktop process health, port `7780`, and token validity. Retry before removing the pairing. |
| `401` or session failure after a desktop reset | The desktop no longer recognizes the saved token. Remove the local entry and pair again. |
| Pairing fails | Confirm the one-time URI has not expired or already been used, and generate a fresh QR code on the intended desktop. |
| HMAC requests fail on every endpoint | Confirm phone and Mac clocks are within five minutes, then check that the saved `client_id` still exists in the desktop device store. Never copy a secret into logs. |
| Mac moved to a new LAN address | Confirm Bonjour traffic is allowed and `_terminal-harbor._tcp` is advertised. Discovery is bounded and only results with the saved `server_id` are eligible; retry after the desktop bridge is healthy. |
| Workspaces load but screen/instructions fail | Check the specific screen or instruction endpoint against the OpenAPI contract and verify the desktop and mobile builds were deployed in the required order. |
| Workspace creation returns `404` | The running desktop GUI predates `POST /v1/workspaces`. Build, deploy, and session-preserving restart the desktop before retrying. |
| Workspace creation returns `400` | Use an existing absolute path on the Mac. Blank input uses the selected workspace root or Mac home directory. |
| Full-screen red error after closing the create dialog | Confirm the mobile build includes the controller-free dialog and run the widget regression test. Restarting the app is safe; paired credentials remain stored. |
| New-tab action returns `404` | Restart a desktop GUI that exposes API version 1.1.0 or newer before updating the mobile app. |
| Up/Down action returns `404` | The running desktop predates the key endpoint. Deploy and session-preserving restart API version 1.2.0 or newer, then retry without re-pairing. |
| Key action returns `400` | Only `left`, `right`, `up`, `down`, `escape`, `ctrl-c`, `space`, `tab`, `shift-tab`, and `backspace` (API 1.14.0) are accepted. A `400` for a new key name means the desktop predates that revision; check the mobile/API pair and the request body before changing credentials. |
| Closing a tab returns `409` | Expected for the final tab. Cancel and use **Close workspace** only if terminating the whole workspace is intended. |
| Workspace closes but refresh disconnects | Closing the final desktop workspace may remove the final GUI window. The confirmed local removal remains visible; relaunch Terminal Harbor if the bridge exited. |
| Volume keys change media volume instead of app text | Confirm Terminal Harbor is foregrounded and the installed Android build contains the `ai.terminalharbor/text_scale` channel. Restart the app before reinstalling; pairing does not need to be removed. |
| Text is too large or small to operate the UI | Press Volume Down at least eight times, then Volume Up twice to restore 100%. Avoid clearing app data because it removes pairings. |
| Text size resets after deployment | Confirm the APK was installed with `pm install -r` or `adb install -r`. Uninstalling or clearing app data removes the private preference. |
| Removed phone still appears on desktop | Expected with the current local-only removal behavior. Perform desktop-side cleanup only as an explicit administrative action. |
| Tailscale ADB cannot connect | Confirm Tailscale and wireless debugging are enabled on the phone, then run `adb connect <tailscale-ip>:5555` and `adb devices -l`. Re-authorize once over USB if Android revoked the debugging trust. |

## Rollback and recovery

- Prefer rolling back both mobile and desktop to a known-compatible pair of
  revisions. API rollback is unsafe if only one side changed incompatibly.
- Installing an older Android APK may be blocked by version-code downgrade
  protection. Do not uninstall or clear data merely to bypass it unless losing
  every local pairing is acceptable.
- Pairing records use a forward migration from the legacy
  `harbor_base_url`/`harbor_device_token` keys. Before changing the stored JSON
  schema, add and test a migration; never assume an app downgrade can read a
  newer schema.
- If recovery requires clearing Android app data, use the system settings or:

  ```sh
  adb shell pm clear ai.terminalharbor.terminal_harbor_mobile
  ```

  This is destructive and requires every desktop to be paired again.

After an operational incident, record the affected versions, timeline, root
cause, recovery steps, and any missing automated test or runbook step without
including credentials.
