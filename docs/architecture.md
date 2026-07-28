# Architecture

```
┌────────────────────────────┐
│ terminal-harbor-mobile     │  Flutter (Android / iOS)
│  - QR scan / manual URI    │
│  - secure device token     │
│  - workspaces + instruction│
└─────────────┬──────────────┘
              │ HTTP JSON (LAN)
              │ Authorization: Bearer <device_token>
              ▼
┌────────────────────────────┐
│ wezterm-gui                │
│  harbor_mobile bridge      │  :7780
│  sidebar Pair mobile + QR  │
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
