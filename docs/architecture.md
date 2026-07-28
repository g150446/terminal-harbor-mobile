# Architecture

```
┌────────────────────────────┐
│ terminal-harbor-mobile     │  Flutter (Android / iOS)
│  - QR scan / manual URI    │
│  - secure device token     │
│  - screen mirror (1s poll) │
│  - instruction + Enter     │
└─────────────┬──────────────┘
              │ HTTP JSON (LAN)
              │ Authorization: Bearer <device_token>
              ▼
┌────────────────────────────┐
│ wezterm-gui                │
│  harbor_mobile bridge      │  :7780
│  sidebar Pair mobile + QR  │  PNG opened in image viewer
└─────────────┬──────────────┘
              │
              ▼
     Harbor workspaces / mux panes
```

## Pairing

1. Desktop mints a one-time token (5 minutes) and shows
   `harbor://pair?v=1&host=<lan-ip>&port=7780&tls=0&token=...` as a QR code.
2. Mobile `POST /v1/pair` with that token and receives a long-lived `device_token`.
3. Token is stored with `flutter_secure_storage`.
4. Subsequent calls use `Authorization: Bearer …`.

## Endpoints

See [`../openapi/harbor-mobile.yaml`](../openapi/harbor-mobile.yaml).

Notable semantics:

- `POST /v1/workspaces/{id}/instruction` — `{text, submit=true}`. The bridge
  pastes the text and then sends **Enter as a real key event**
  (`pane.writer()`), so shells/AI agents actually execute the line. A CR
  inside a bracketed paste would be inserted literally, never executed.
- `GET /v1/workspaces/{id}/screen?lines=N` — last N lines (default 60,
  max 200) of the workspace's active pane as plain text. The detail screen
  polls this every second and auto-scrolls only when the user is near the
  bottom.

Desktop-side design notes (threading, QR PNG rationale, window centering):
[`docs/mobile-bridge.md`](https://github.com/g150446/terminal-harbor/blob/main/docs/mobile-bridge.md)
in the desktop repo.
