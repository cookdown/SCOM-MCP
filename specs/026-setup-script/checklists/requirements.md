# Specification checklist — 026 · Setup script

**Date** 2026-11-22 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. The check is: after the script runs, `scom_test_connection` from the client returns `isConnected: true` with the saved account's SCOM identity, and no written file holds the password.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. There is no new SCOM SDK call. The references are `CredWrite`, `FolderBrowserDialog` and the management server's `SDK Binaries` folder. The target is account B, with the process running as another account, plus a copied SDK folder. The expected structured result is in the handoff.
- [x] The happy path demonstrates one qualifying client result, through Claude Code on the entry the script registered. The named failure, a broken SDK folder, is a real failure of the script under test. There is no second success path.
  - **For the plan's Constitution Check:** the named failure is checked from the script's exit code and the absence of an entry and a registration, not from a client tool call. The story's tool is the script, so the failure stops before the client has a server to call.
- [x] The stop condition and out-of-scope list bound the work. Story 025 must merge first. The host change, `appsettings.json`, packaging and remote setup are excluded.
- [x] Any likely mistake is documented for tuning: running as a different account, and advice that puts the password on a command line or in config. The proof requires only the two named checks. The interactive dialogs and Claude Desktop are a manual observation recorded in the proof, not a third check.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint. FR-003's never-a-managed-string rule and FR-008's location are constraints checked in review. Everything else is observable in the two checks, the manual observation or the development checks.
- [x] The spec identifies decisions and assumptions that materially affect the proof.
  - Decided: the clients, the management server in the client env, the proof approach and the self-check over stdio.
  - Dependency: story 025.
  - Unverified: the client configuration can be scripted on the recorded versions.
  - `-Name` and `-CredentialTarget` exist because the retained checks need story-owned names. That is Principle V's concrete use.

No open question changes the proof.
