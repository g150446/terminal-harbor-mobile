# Architecture

```
┌────────────────────────────┐
│ terminal-harbor-mobile     │  Flutter (Android / iOS)
│  - QR scan / manual URI    │
│  - multiple secure pairings│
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
3. Token, computer name, and host name are stored as a paired-device record
   with `flutter_secure_storage`; multiple records can be retained.
4. App startup lists local records without making network requests. Selecting a
   device checks `/v1/session` and then loads its workspaces.
5. Subsequent calls use `Authorization: Bearer …`.

### Paired-device storage

`CredentialStore` keeps the encrypted `harbor_paired_devices_v1` value as a
JSON array. Each record contains:

- `id`: mobile-local UUID used for selection and deletion;
- `base_url`: bridge URL and duplicate-pairing key;
- `device_token`: bearer token;
- `device_name`: Mac computer name returned by `/v1/session`, when available;
- `host_name`: network host name returned by `/v1/session`, when available.

The legacy `harbor_base_url` and `harbor_device_token` keys are migrated into
one array record on the first load, then deleted. Re-pairing the same
`base_url` retains the record ID and replaces its token and metadata. A changed
IP address is a different URL and can therefore appear as a separate record.

Removing a device deletes only the local secure-storage record. The desktop
bridge currently has no token-revocation endpoint, so its persisted
`mobile-devices.json` entry remains until desktop-side management is added.

### App state and connection flow

`HarborAppState` uses four phases:

1. `deviceList`: load and show local records; no session or workspace request
   is made during bootstrap.
2. `pairing`: scan or paste a pairing URI. A successful pair is saved and
   immediately selected.
3. `connecting`: set the selected credentials, call `/v1/session`, update its
   names, and fetch workspaces.
4. `ready`: show and operate on the selected desktop's workspaces.

Connection failures return to `deviceList`, attach the error to that record,
and preserve its token for retry. **Switch device** clears only in-memory active
credentials and workspaces. It does not modify secure storage.

## File map for paired devices

| File | Responsibility |
|---|---|
| `lib/core/storage/credentials.dart` | Pair record model, JSON serialization, secure storage, and legacy migration |
| `lib/core/app_state.dart` | List bootstrap, pairing, selected connection, metadata refresh, switching, and removal |
| `lib/core/api/client.dart` | Active credentials and backward-compatible `/v1/session` parsing |
| `lib/features/devices/paired_device_list_screen.dart` | List, empty/error states, add action, selection, and delete confirmation |

## Endpoints

See [`../openapi/harbor-mobile.yaml`](../openapi/harbor-mobile.yaml).

Notable semantics:

- `GET /v1/session` returns `version`, `host_name`, and, on updated desktop
  builds, `device_name`. The latter is optional on mobile for compatibility
  with older desktops.

- `POST /v1/workspaces/{id}/instruction` — `{text, submit=true}`. The bridge
  pastes the text and then sends **Enter as a real key event**
  (`pane.key_down()`), so the terminal encodes it for the active keyboard
  protocol and shells/AI agents actually execute the line. A CR inside a
  bracketed paste would be inserted literally, never executed.
- `GET /v1/workspaces/{id}/screen?lines=N` — last N lines (default 60,
  max 200) of the workspace's active pane as plain text. The detail screen
  polls this every second and auto-scrolls only when the user is near the
  bottom.

Desktop-side design notes (threading, QR PNG rationale, window centering):
[`docs/mobile-bridge.md`](https://github.com/g150446/terminal-harbor/blob/main/docs/mobile-bridge.md)
in the desktop repo.
