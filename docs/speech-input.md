# Workspace Speech Input Runbook

Maintenance notes for the workspace microphone feature. This feature dictates
text to the active AI agent; it is intentionally separate from any future
app-management voice assistant. That assistant is designed, but not
implemented, in [`voice-control.md`](voice-control.md).

## User-visible contract

- A microphone tap starts a continuous visible session; the red Stop button is
  the only user action that ends it.
- Android still recognizes one utterance per native request. Mobile restarts
  requests after results, speech timeouts, and no-match boundaries.
- The transcript is inserted at the current selection in the instruction field.
- Recognition never sends text or presses Enter. The user reviews and submits it.
- Failure to load contextual hints must not disable ordinary speech recognition.

## Data flow and ownership

1. `WorkspaceDetailScreen` requests
   `GET /v1/workspaces/{id}/speech/hints` through `HarborAppState`.
2. The desktop bridge derives, scores, de-duplicates, and bounds the hints.
3. Flutter calls the `ai.terminalharbor/speech` Android method channel.
4. `MainActivity` invokes Android's configured system `SpeechRecognizer` and
   returns up to five alternatives. Flutter inserts the first result and starts
   another request until Stop is tapped.

Key mobile files are:

| File | Responsibility |
|---|---|
| `lib/features/workspaces/workspace_detail_screen.dart` | UI state, hint fallback, device locale, draft insertion |
| `lib/core/speech/harbor_speech_recognizer.dart` | Typed method-channel wrapper |
| `android/app/src/main/kotlin/.../MainActivity.kt` | Permission, recognition intent, language switching, errors |
| `lib/core/api/client.dart` | Authenticated hint request and parsing |
| `openapi/harbor-mobile.yaml` | Shared API 1.3.0 contract |

The desktop implementation is `wezterm-gui/src/harbor_mobile.rs` in the sibling
`terminal-harbor` repository. Deploy and restart the desktop GUI before mobile
when changing hint generation or the API.

## Continuous-session state

Android's recognizer remains one-shot; continuity is coordinated in
`WorkspaceDetailScreen`:

- `_speechActive` keeps the red Stop state visible across native requests.
- `_speechRecognizerStarted` records whether Stop must be forwarded to Android.
- `_speechStopRequested` prevents duplicate Stop calls and prevents a restart.
- A successful result is inserted, followed by a 150 ms delay and a new request.
- Error 6 (speech timeout) and error 7 (no match) wait 250 ms and restart.
- Other platform errors end the session and remain visible to the user.

Do not set `_speechActive` to false before `stopListening` completes. The final
native result can arrive after Stop, and must be inserted before the loop exits.
The stopping state disables the button and displays an hourglass so repeated
taps cannot race the pending result.

## Languages and contextual hints

Flutter uses `platformDispatcher.locale`, not `Localizations.localeOf`, because
an app without localization configuration can otherwise report `en-US` on a
Japanese device. Android uses that device language as primary. On Android 14+
it enables balanced language switching and detection with `ja-JP` and `en-US`
as the allowed languages. Older Android versions recognize the primary device
language only. Android 13+ receives up to 96 terms through
`EXTRA_BIASING_STRINGS`; older services ignore contextual biasing.

The desktop may derive hints from workspace and agent names, directory entry
names (depth 3, at most 400 entries), and the active pane's last 160 rendered
lines. It must exclude hidden/generated directories, secret-shaped values,
hashes, IP addresses, private absolute paths, file contents, and full
conversation history. Never log hints or transcripts in production.

## Permissions and privacy

Android requires `RECORD_AUDIO`. The app does not record or retain audio, but
the configured recognition provider may process it remotely. Permission denial
is recoverable in **Settings > Apps > Terminal Harbor > Permissions**. Do not
grant microphone permission automatically during deployment.

## Validation and deployment

```sh
/Users/example/flutter/bin/flutter analyze
/Users/example/flutter/bin/flutter test
/Users/example/flutter/bin/flutter build apk --debug --split-per-abi
adb devices -l
adb -s <serial> install -r \
  build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk
```

Prefer USB for the 94 MB debug APK. If only Tailscale ADB is available, use
`adb push -z none`, compare local and remote SHA-256, then run `pm install -r
-t`; this avoids accepting a truncated transfer. Increment the build number in
`pubspec.yaml` before deployment so Android does not reject the update as a
version downgrade.

On a physical Japanese device, test multiple utterances separated by several
seconds of silence, then verify that listening continues until Stop. Also test
Japanese-only, English-only, and mixed Japanese/English speech. Speak a visible
terminal identifier and a nearby filename. Confirm the draft is correct,
remains editable, and is not sent.

## Troubleshooting

```sh
adb shell dumpsys package ai.terminalharbor.terminal_harbor_mobile
adb shell settings get secure voice_recognition_service
adb shell cmd package query-services -a android.speech.RecognitionService
adb logcat -d -v threadtime TerminalHarborSpeech:V '*:S'
```

Check `RECORD_AUDIO: granted=true`, an enabled recognition service, and the
numeric `speech_error_<n>` shown to the user. Errors 7 and 6 mean no match and
no speech; 8 means busy; 9 is permission; 12/13 mean the language is unsupported
or its model is unavailable. For 12/13, update the Google speech service and
install Japanese and English recognition languages in Android settings.

If speech works but identifiers do not, call the hint endpoint directly and
confirm the running desktop exposes API 1.3.0. A 404 from an older desktop is
non-fatal: mobile deliberately continues without hints. Do not clear app data
while troubleshooting because that permanently removes every pairing.
