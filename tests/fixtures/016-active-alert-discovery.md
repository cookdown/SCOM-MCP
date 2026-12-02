# Find alerts fixtures — story 016

**Reader:** the builder planning or rerunning this story's two client checks. These are fixture criteria, not prepared or verified lab evidence. Lab-specific values belong in ignored `tests/fixtures/local/` files; connection settings stay in local client profiles.

- **Objects:** visible alerts in one assigned lab management group, read independently of the MCP tool under test.
- **Criterion:** at least one active alert older than the default recent window; a custom non-Closed state represented among the active alerts; enough active alerts to cross two small requested pages; and more than 200 newer Closed alerts. These conditions expose both a raised-time cutoff and filtering only after taking the newest 200 rows. Keep the visible population stable during the retained check and choose a small active population so traversal stays short.
- **Request:** omit `resolutionState`, follow continuation over the active population, then make one explicit `resolutionState: 255` request. The named failure reuses an active-query cursor with the Closed filter, deliberately changing its query scope.
- **Expected result:** default traversal equals the independently observed active ID set without duplicates, including the old and custom-state alerts and excluding Closed rows. The explicit filter returns only Closed rows, with at least one independently known qualifying ID. The changed-filter cursor fails clearly and never silently restarts a query.
- **Local record:** management group/effective identity, observation interval, independent active IDs and resolution codes, independently known Closed IDs, the newer-Closed count, chosen small valid limit, and fixture ownership/handoff. Never derive expected IDs from the MCP response itself.
- **Preparation:** use existing qualifying content where available. Any event generation or state changes require an assigned lab and owned disposable fixture in the plan. Do not close unrelated alerts to simplify the test. Changes during the retained run invalidate its stable-population premise; repeat after stabilisation or record the limit rather than asserting snapshot consistency.

- **Saved traversal:** all pages carry the initial capture interval and fixed expiry. Replay one continuation within its lifetime and compare captured rows/values and unchanged expiry. Keep this read-only live fixture stable; simulated source changes and expiry/invalidation are separate local development probes, not extra retained client scripts.

## Local record for client checks

Save one ignored JSON file from independent SDK observations before running the two scripts. Use GetMonitoringAlerts and GetMonitoringAlertsCount with the predicates below, then verify the same distinct IDs using GetPartialMonitoringAlertReader at the planned SDK batch size. Use SCOM's UTC timestamps and the SDK-reported group and identity.

- Top level holds profile, managementServer, managementGroup, identity, observedStartUtc, observedEndUtc, oldAlertId and limit. Use limit 1 and keep the old alert's actual GUID.
- In reads, provide an entry with predicate set to "ResolutionState <> 255", matches set to the result of the ID comparison, and activeRows containing objects with id, numeric resolutionState and timeRaised.
- Add an entry with predicate set to "ResolutionState = 255", matches set to the result of its ID comparison, closedIds containing the complete independent ID set, and closedNewerThanDns containing the count of Closed rows raised after the independently read older active alert.
- Repeat the independent observation after the checks and compare the two populations before recording the verdict. Record the fixture ownership and handback in the story proof.
