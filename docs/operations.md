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
- the phone and desktop being able to reach each other on the same LAN;
- a valid long-lived device token created from a one-time pairing URI.

The app does not discover desktops automatically and makes no network requests
at startup. It contacts a desktop only after the user selects a saved pairing.
The desktop implementation and its persisted device records live in the
`terminal-harbor` repository, so API changes must be coordinated across both
repositories.

## Security and data handling

- Pairing records are stored with `flutter_secure_storage` under
  `harbor_paired_devices_v1`. Each record contains a bridge URL, bearer token,
  local UUID, and optional computer and host names.
- Treat pairing URIs, bearer tokens, secure-storage dumps, QR codes, and desktop
  `mobile-devices.json` contents as secrets. Never add them to issues, logs,
  screenshots, fixtures, or commits.
- The current LAN protocol may use plain HTTP (`tls=0`), and Android explicitly
  permits cleartext traffic. Use it only on a trusted network; do not expose
  port `7780` to the internet.
- Removing a device in the app deletes only the phone's local record. There is
  currently no server-side revoke endpoint, so a suspected token compromise
  requires an explicit desktop-side administrative cleanup and re-pairing.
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
desktop on the same LAN:

1. Start with two saved pairings and restart the app. Confirm that the paired
   device list appears without connecting to either desktop.
2. Select each desktop and confirm its computer name, host name, and workspaces.
3. Switch workspaces, view the mirrored screen, and send an instruction. Confirm
   that Enter is delivered and the resulting output appears.
4. Stop one desktop bridge and select it. Confirm that the app returns to the
   device list, shows an error, and keeps the pairing for retry.
5. Use **Switch device** and confirm that no pairing is deleted.
6. Remove one device and confirm that the other pairing remains usable.
7. Pair the same bridge URL again and confirm that it updates the existing entry
   rather than creating a duplicate.

## Build and distribution status

The application version is controlled by `version` in `pubspec.yaml` as
`<versionName>+<versionCode>`. Increment both appropriately before distributing
an update; Android upgrades require a higher `versionCode`.

For internal Android validation:

```sh
flutter build apk --debug
adb devices -l
adb -s <device-ip>:5555 install -r build/app/outputs/flutter-apk/app-debug.apk
```

The helper `scripts/adb-wifi.sh` can enable, inspect, and disable Wi-Fi ADB.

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
| Workspaces load but screen/instructions fail | Check the specific screen or instruction endpoint against the OpenAPI contract and verify the desktop and mobile builds were deployed in the required order. |
| Removed phone still appears on desktop | Expected with the current local-only removal behavior. Perform desktop-side cleanup only as an explicit administrative action. |
| Wi-Fi ADB cannot connect | Reconnect USB, unlock and authorize the phone, confirm the same Wi-Fi network, then run `scripts/adb-wifi.sh status` followed by `scripts/adb-wifi.sh on`. |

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
