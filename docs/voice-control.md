# Voice App Control Design (planned)

Design record for a voice assistant that operates the app itself: switching
workspaces and tabs, changing the running agent's model, and starting or
stopping agents. **Nothing in this document is implemented yet.**

This is deliberately separate from the shipped workspace microphone feature in
[`speech-input.md`](speech-input.md). That feature dictates text into the
instruction field and never sends it. This one issues actions. Keep the two
features and their code paths distinct; the safety rules differ.

## Why a small local model is enough

The action space is closed and small. Every operation under consideration maps
onto endpoints that already exist in API 1.3.0:

| Intent | Endpoint |
|---|---|
| Switch workspace | `POST /v1/workspaces/{id}/activate` |
| Switch tab | `POST /v1/workspaces/{id}/tabs/{tabId}/activate` |
| Send text to the agent | `POST /v1/workspaces/{id}/instruction` `{text, submit}` |
| Send a control key | `POST /v1/workspaces/{id}/key` |
| Read result | `GET /v1/workspaces/{id}/screen` |

So the task is intent classification plus slot filling, not open-ended
reasoning. A 2.6B-class local model (LFM2.5-2.6B was the candidate evaluated)
is adequate for this. Two conditions make it adequate:

- **Constrained decoding is mandatory.** Enforce the output schema with a GBNF
  grammar or JSON schema at the inference server. Without it, malformed JSON
  from a model this size is a constant failure mode.
- **The model must not resolve names from memory.** Inject the live
  `GET /v1/workspaces` and `/tabs` results into the prompt and have the model
  select an existing ID. Prefer resolving fuzzy matches deterministically in
  code and leaving only the verb to the model.

### Why not an agent framework

Agent frameworks (pi, Hermes-style tool-calling agents, and similar) supply
planning loops, tool discovery, retries, and autonomous multi-step execution.
Every one of those is a liability here, because each step is a keystroke into a
live AI coding session on the user's Mac. Voice control also has a latency
budget around 300-500 ms that a planning loop will exceed. What is needed is a
parser, not an agent.

Keep the intent-generation stage behind a single interface so the model can be
swapped without touching the architecture. If LFM2.5-2.6B proves unreliable at
structured output for Japanese input, a hardened function-calling fine-tune is
a drop-in replacement for that one stage.

## Placement

Run the model on the Mac, next to the desktop bridge, and expose it as a new
`POST /v1/voice/intent` on `harbor_mobile.rs` that accepts a transcript and
returns a structured plan.

- The phone stays thin, and the model can be replaced without rebuilding the APK.
- The grounding context (workspace list, tab list, screen text) already lives on
  the bridge.
- Requiring the desktop to be running costs nothing, because the whole app is
  already a remote control for that desktop.

Keep Android `SpeechRecognizer` as the ASR stage. Sending audio to the Mac adds
round-trip latency and forfeits the `EXTRA_BIASING_STRINGS` contextual biasing
that `/v1/workspaces/{id}/speech/hints` already feeds it.

## Safety model

`POST /v1/workspaces/{id}/instruction` with `submit: true` executes an arbitrary
line inside a running AI agent that can write files. A misparse from a 2.6B
model must not reach that endpoint unchecked. Tier the intents:

| Tier | Intents | Behavior |
|---|---|---|
| Reversible | workspace/tab switch, screen read, `escape` | Execute immediately |
| Known-safe commands | `/model`, `/status`, `/cost`, `/context` | Execute immediately |
| Everything else | `/exit`, `/clear`, `/compact`, arbitrary text | Confirm, or fall back to `submit: false` so the existing draft field and send button apply |

The allowlist check must be exact string matching on the normalized command,
**not** a judgement the model is asked to make. Delegating the safety boundary
to the model makes the boundary probabilistic.

Multi-step and irreversible sequences always confirm. "Close Claude and open
Codex" is the motivating example: it is two steps and it destroys a session.

## Worked example: switching the Claude model

`/model` is a Claude Code command. Sending it to a pane running Codex or a
plain shell produces an error at best. `Workspace.process` already reports the
foreground process, so gate on it before emitting any agent-specific command:

```
process != "claude"  ->  stop, report "Claude is not running here"
```

`Screen.alt_screen` additionally indicates a full-screen TUI is in front.

### Phase 1 — one-shot switch (no API change)

`/model` accepts an argument, so the interactive picker can be bypassed:

```json
POST /v1/workspaces/{id}/instruction
{"text": "/model opus", "submit": true}
```

Normalize spoken model names to aliases with a deterministic lookup table, not
the model. Recognition returns katakana ("オーパス", "ソネット", "オーパスプラン"),
and the set of valid aliases changes over releases. Keep the table in
configuration so it can be corrected without a code change.

### Phase 2 — verify and report back

A voice user is not looking at the screen, so the action is not complete until
the result has been confirmed and spoken back. This, rather than picker
navigation, is where multiple steps earn their place.

1. `GET /v1/workspaces` — confirm `process == "claude"`
2. `POST /v1/workspaces/{id}/instruction` `{"/model opus", submit: true}`
3. Wait ~300 ms
4. `GET /v1/workspaces/{id}/screen?lines=20` — detect the switch line or an error
5. Report the outcome to the user

Step 4 is not optional. An invalid alias, or a misrecognition such as
`/mo del opus`, fails silently otherwise.

### Phase 3 — picker navigation (API change required)

The `key` enum is `[up, down, escape, ctrl-c, space, tab, shift-tab]`. It has no `enter`, so an
interactive picker cannot be confirmed today; `instruction` with `submit: true`
is the only path that delivers Enter, and it requires accompanying text.

Adding `enter` opens a general route: `/model` with no argument, read the real
options with `GET /screen`, move with `up`/`down`, confirm with `enter`. This
needs no alias table and therefore does not go stale. It also unlocks every
other interactive prompt, including `/agents` and permission dialogs, which is
what justifies the change rather than `/model` alone.

Per `CLAUDE.md`, this requires keeping three definitions in agreement: the
mobile `HarborTerminalKey` values, the `key` enum in
`openapi/harbor-mobile.yaml`, and `terminal_key_code()` in
`wezterm-gui/src/harbor_mobile.rs` of the sibling `terminal-harbor` repository.
Deploy and restart the desktop before testing mobile.

## Suggested order

1. Define `POST /v1/voice/intent` in `openapi/harbor-mobile.yaml` and bump the
   API version; implement it on the desktop bridge against a local inference
   server with constrained decoding.
2. Phase 1 and Phase 2 for `/model`, plus the workspace and tab switch intents.
   These need no API change beyond step 1.
3. Phase 3 `enter` support, coordinated across the three definitions above.

## Verification notes

Nothing here is testable until step 1 exists. When it does, the checks that
matter are: intent parsing against Japanese and mixed Japanese/English
transcripts; the `process` gate rejecting `/model` on a non-Claude pane; the
allowlist rejecting a command that is one character off; and the Phase 2 screen
read correctly reporting a failed switch. Never log transcripts, resolved
commands, or screen text in production.
