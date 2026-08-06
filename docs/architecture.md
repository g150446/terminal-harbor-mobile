# Architecture

Terminal Harbor Mobile stores paired Macs locally and contacts a Mac only after
the user selects it. A paired Mac is identified by a persistent `server_id`,
not by its current address.

## Pairing and authentication

New desktop builds emit an additive v1 pair URI containing `sid`,
`auth=hmac-sha256-v1`, and typed `endpoint` values. The existing `host`,
`port`, `tls`, and one-time `token` remain for old clients.

The new client never transmits the pairing token or its long-lived device
secret. It signs the pair request with HMAC-SHA256 and both peers derive a
32-byte device secret with HKDF-SHA256 from the pair token, server ID, client
ID, and client nonce. Every later request includes client ID, timestamp, random
nonce, and a signature over method, request target, and body hash. Every
response is also signed and bound to the request nonce.

Bearer authorization remains only for compatibility with old desktop builds.
An existing pairing is upgraded after a Bearer-authenticated `/v1/session`
returns its `server_id` and `client_id`; its existing token then becomes the
HMAC key. A legacy URL that is no longer reachable is not reassociated by host
name because host names do not prove identity.

## Endpoint resolution

Saved endpoints are grouped in this order:

1. `tailscale_https`
2. `tailscale_direct`
3. `lan`
4. `legacy`

The last successful endpoint is preferred only inside its own group. If saved
Tailscale routes fail, the app uses Bonjour/DNS-SD
`_terminal-harbor._tcp.local.` to resolve current LAN IP addresses and accepts
only a service whose `sid` matches and whose signed `/v1/identity` response
verifies. Discovery runs only after device selection and stops after five
seconds.

Falling back from Tailscale to LAN requires one confirmation per Mac. LAN HTTP
protects credentials and integrity through HMAC but does not hide response or
request contents from the local network. Tailscale HTTPS is therefore the
preferred route.

## Storage

`CredentialStore` writes `harbor_paired_devices_v2` using platform secure
storage. Each record contains a local record ID, server/client IDs, auth mode,
secret, typed endpoints, last successful endpoint, LAN permission, and display
metadata. The v1 array and the older single-device keys are copied to v2 and
deleted only after the v2 write succeeds. Deduplication uses `server_id` when
available and the legacy URL otherwise.

## Main components

| Component | Responsibility |
|---|---|
| `lib/core/api/client.dart` | Pair derivation, signed HTTP, response verification, legacy compatibility |
| `lib/core/discovery/harbor_discovery.dart` | Bounded Bonjour discovery and resolved-address conversion |
| `lib/core/storage/credentials.dart` | Endpoint/device models and secure-storage migration |
| `lib/core/app_state.dart` | Route ordering, identity checks, fallback consent, and active session |

## Contextual speech input

Workspace speech input is separate from application-management automation. The
Android performs consecutive one-shot requests while the microphone session is
active and returns text to the existing instruction field; recognition never
submits the instruction. Only the Stop button ends the visible session. Before
listening, the client requests `/v1/workspaces/{id}/speech/hints`. The desktop
derives at most 96 terms from workspace and agent names, directory entry names,
and the active pane's last 160 rendered lines. Hidden/generated directories,
secret-shaped values, full conversations, and file contents are not returned.
Android 13 and newer pass these terms through `EXTRA_BIASING_STRINGS`; older
recognizers continue without contextual bias.

Language behavior, privacy boundaries, and component ownership are maintained
in [`speech-input.md`](speech-input.md).

The API contract is in [`../openapi/harbor-mobile.yaml`](../openapi/harbor-mobile.yaml).
