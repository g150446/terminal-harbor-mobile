# Repository Guidelines

## Project Structure & Module Organization

The HTTP contract is `openapi/harbor-mobile.yaml`; operational and design
decisions are documented in `docs/`. Do not edit generated `build/` or
`.dart_tool/` files.

The sibling Terminal Harbor desktop app (the Mac-side bridge that serves this
API) lives at `/Users/example/projects/harbor/terminal-harbor`. Its mobile bridge is
implemented in Rust at `wezterm-gui/src/harbor_mobile.rs`; the `/v1/workspaces/
{id}/key` handler and its `terminal_key_code()` mapping define which terminal
keys the API accepts. Keep the mobile `HarborTerminalKey` values, the OpenAPI
`key` enum, and that Rust mapping in agreement.

## Build, Test, and Development Commands

Use the repository’s supported Flutter SDK, then run:

```sh
flutter build apk --debug --split-per-abi
adb devices -l                  # verify the target before deployment
```

When changing the shared mobile API, update the OpenAPI file and the sibling
Terminal Harbor desktop bridge first. Restart the desktop process before mobile
end-to-end testing; it listens on port `7780`.

## Coding Style & Naming Conventions

Run `dart format` on changed Dart files. Keep networking in `HarborApiClient`,
application transitions in `HarborAppState`, and UI behavior in feature widgets.
Preserve existing dependency injection so clients and storage remain testable.

## Testing Guidelines

Name tests by observable behavior.
Add unit tests for parsing, authentication, state transitions, and request
payloads. Add widget regressions for layout, dialogs, IME handling, and button
enablement. Run `flutter analyze` and the complete `flutter test` suite before
committing. Platform-channel changes must also compile in an Android APK.

## Documentation Maintenance

Whenever code is added or modified, review the related maintenance
documentation in the same change. Update it whenever the implementation would
otherwise make the documentation incomplete, inaccurate, or misleading. In
particular, keep `docs/`, `README.md`, API specifications, operational
procedures, and design-decision records aligned with changes to:

- External or internal APIs, data formats, and communication contracts.
- Architecture, component responsibilities, and dependencies.
- Build, test, deployment, configuration, and operational procedures.
- Security, authentication, storage, migration, recovery, and rollback behavior.
- User-visible behavior, constraints, and compatibility requirements.

For shared mobile API changes, update `openapi/harbor-mobile.yaml` and the
sibling Terminal Harbor desktop bridge as described above. For pairing,
destructive workspace actions, deployment, or rollback changes, review and
update `docs/operations.md`. Record significant design decisions and their
rationale in `docs/`.

If no suitable document exists and future maintainers need context, add a
focused Markdown file under `docs/` that explains the reason for the change,
its assumptions and impact, and how to verify it. Do not create documentation
for trivial refactors or self-evident fixes. When documentation does not need an
update, state that fact and the reason briefly in the completion report.

When reporting a commit or a push, report the documentation maintenance too:
name the documents updated in the same change and what they now say. A report
that lists only code and tests leaves the reader unable to tell whether this
section was applied or silently skipped.

## Commit & Pull Request Guidelines

Recent commits use short imperative subjects such as `Add volume-key text
scaling` or `Improve mobile terminal input controls`. Keep each commit focused
and include related tests and documentation. Pull requests should describe the
user-visible change, API/desktop compatibility, verification commands, and
deployment impact. Include screenshots for UI changes and link relevant issues.

## Security & Operations

Never log or commit pairing URIs, device tokens, HMAC secrets, QR contents, or
private topology. Preserve secure-storage migrations and stable server-ID
verification. Consult `docs/operations.md` before changing pairing, destructive
workspace actions, deployment, or rollback behavior.
