# Specification checklist — 025 · Credential Manager connection

**Date** 2026-11-22 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. The check is: `scom_test_connection` returns `isConnected: true` with the saved account's SCOM identity while the process runs as another account.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. These are `ManagementGroupConnectionSettings` with a `SecureString` read through `CredRead`, account B saved under a story target with the process running as A, and the structured result in the handoff.
- [x] The happy path demonstrates one qualifying client result. The named failure, a wrong password saved in the entry (clarified 2026-11-22), is a real tool failure on the new credential path. There is no second success path.
- [x] The stop condition and out-of-scope list bound the work. The setup script, the WinRM path and removing the environment path are all excluded.
- [x] Any likely mistake is documented for tuning: the identity echo, and advice to fall back to `SCOM_PASSWORD`. The proof requires only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint. FR-004's no-managed-string rule and FR-007's documentation are constraints checked in review. The rest are observable in the client or the development checks.
- [x] The spec identifies decisions and assumptions that materially affect the proof.
  - Environment credentials take precedence.
  - The default target is `cookdown-scom-mcp`.
  - A story-owned target is used, so a test never overwrites an operator's entry.
  - Unverified: `CredRead` works for the account that launches the reference client.

No open question changes the proof.
