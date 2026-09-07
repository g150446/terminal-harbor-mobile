# Voice App Control

Voice control that operates Terminal Harbor itself: switching workspaces (and,
later, tabs and agents). This is separate from the shipped workspace microphone
feature in [`speech-input.md`](speech-input.md). That feature dictates text into
the instruction field and never sends it. This one issues actions. Keep the two
features and their code paths distinct; the safety rules differ.

## Why a small classifier is enough

The action space is closed and small. Every operation under consideration maps
onto endpoints that already exist:

| Intent | Endpoint |
|---|---|
| Switch workspace | `POST /v1/workspaces/{id}/activate` |
| Switch tab | `POST /v1/workspaces/{id}/tabs/{tabId}/activate` |
| Send text to the agent | `POST /v1/workspaces/{id}/instruction` `{text, submit}` |
| Send a control key | `POST /v1/workspaces/{id}/key` |
| Read result | `GET /v1/workspaces/{id}/screen` |

So the task is intent classification plus slot filling, not open-ended
reasoning. A small OpenRouter chat model is adequate when:

- **JSON-only replies.** Ask for a closed `{intent, target}` object. Without
  that, malformed JSON is a constant failure mode.
- **The model must not invent names.** Inject the live public workspace labels
  and have the model return a `directory` / `name` / `id` from that list.
  Resolve the match deterministically in code.

### Why not an agent framework

Agent frameworks supply planning loops, tool discovery, retries, and autonomous
multi-step execution. Every one of those is a liability here, because each step
is a keystroke into a live AI coding session. Voice control also has a latency
budget that a planning loop will exceed. What is needed is a parser, not an
agent.

## Placement

Call OpenRouter from the Mac desktop bridge and expose it as
`POST /v1/voice/intent` on `harbor_mobile.rs`.

- Clients stay thin (Handy, Flutter, future ASR fronts).
- The grounding context already lives on the bridge.
- Requiring the desktop to be running costs nothing; the whole product is a
  remote control for that desktop.

Handy Harbor Control Mode is the Phase 1 client: it pairs over the existing
HMAC mobile bridge, keeps the derived secret in macOS Keychain, and posts
transcripts only to `/v1/voice/intent` (no clipboard paste).

## Safety model

| Tier | Intents | Behavior |
|---|---|---|
| Reversible | workspace switch (Phase 1), later tab switch / screen read | Execute immediately when unambiguous |
| Known-safe commands | `/model`, `/status`, `/cost`, `/context` | Future; allowlist exact strings in code |
| Everything else | `/exit`, `/clear`, agent start/stop, arbitrary text | Confirm, or do not execute |

The allowlist check must be exact string matching on the normalized command,
**not** a judgement the model is asked to make. Multi-step and irreversible
sequences always confirm. "Close Claude and open Codex" is the motivating
example: it is two steps and it destroys a session.

## Phase 1 (implemented)

API version **1.7.0**:

1. `POST /v1/voice/intent` in `openapi/harbor-mobile.yaml`.
2. Desktop handler in `wezterm-gui/src/harbor_mobile.rs` against OpenRouter
   (`deepseek/deepseek-v4-flash-0731` by default, configurable in Harbor settings).
3. Only `switch_workspace` executes. The model returns `intent` + a `target`
   taken from the live workspace list; code normalizes Codex／コーデックス and
   Claude／クロード, scores public labels, and switches only on a unique match.
   Success focuses the Harbor window. Ambiguous / unknown / unsupported / model
   failure leave state unchanged.
4. Handy Harbor Control Mode sends authenticated transcripts; Desktop Control
   and normal paste transcription stay independent.
5. API **1.8.0** `POST /v1/pair/local` lets same-Mac Handy pair over loopback
   without a QR URI. LAN clients still use Pair mobile + `/v1/pair`.

Do not log transcripts, model prompts, or model outputs in production.

## Later phases

- Tab switch using the same endpoint with a wider intent enum.
- Agent start/stop and model changes with process gates, screen verification,
  and explicit confirmation for irreversible steps.
- Optional `enter` on `/key` if interactive pickers need it (coordinate OpenAPI,
  Rust `terminal_key_code()`, and mobile `HarborTerminalKey`).

## Verification

- Japanese, English, and mixed transcripts resolve workspace name, directory
  basename, and Codex/Claude display names.
- Duplicate agents, unknown targets, and unsupported commands never switch.
- OpenRouter missing key, timeout, bad JSON, HTTP failure, bad HMAC, and expired
  signatures leave the current workspace alone.
- Handy normal transcription and Desktop Control still paste / inject as
  before; Harbor mode alone suppresses paste.
