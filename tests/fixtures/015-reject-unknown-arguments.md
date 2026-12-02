# Unsupported arguments fixtures — story 015

**Reader:** the builder planning or rerunning this story's two client checks. These are fixture criteria, not prepared or verified lab evidence. Lab-specific values belong in ignored `tests/fixtures/local/` files; connection settings stay in local client profiles.

- **Object:** an existing alert visible to the assigned SCOM identity; reuse the [recent-alert criteria](README.md) rather than generating an alert if one qualifies.
- **Criterion:** independently record its ID and a UTC `since` value that includes it in a supported `scom_list_recent_alerts` request. Ensure it is among the rows returned at the chosen valid `limit`.
- **Request:** the supported request, then the same input separately extended by `resolutionState: 0` and `computer: "AGENT01.scomlab.test"`. These keys remain unsupported on the recent-alert tool even if a different tool later supports state filtering.
- **Expected result:** the supported request includes the known ID; both extra-key requests fail before handler execution, identifying the invalid keys and accepted `since`/`limit` keys. A dispatch-boundary observation is needed to substantiate the no-execution claim.
- **Local record** — Save the exact fields `profile`, `managementServer`, `managementGroup`, `identity`, `alertId`, `timeRaised`, `since` (UTC with a trailing Z), `limit` (integer) and `observedAt` (UTC). Pass the ignored JSON file to the test scripts as `-FixturePath`. No alert changes are part of this story's checks.
