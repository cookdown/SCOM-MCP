# Get SCOM Overview specification

Design brief for story 021. The [numbered specification](../specs/021-get-scom-overview/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

`scom_get_overview` is the starting point for “How is our monitored environment doing?” The initial spec returns three counts for the connected management group, scoped to the caller’s visibility:

- Alerts currently open.
- Alerts currently open that were raised within the lookback window.
- Critical alerts currently open.

The optional `hours` parameter accepts whole hours from 1 to 168, defaults to `24` and applies only to the second count. Total open and critical open counts cover all currently open alerts.

[Flapping alerts follow-up](#overview-flapping-alerts) is deferred from the initial three-count overview.

Management group infrastructure status stays in `scom_get_management_group_status`. Future overview specs can add more signals about the monitored environment. C15 supports open-state, severity and time-raised filters and counts matching alert rows without fetching them. Verify the three counts together through the tool.

## Overview flapping alerts

Investigate adding a flapping-alert signal to Overview. Use Q18 to define what qualifies and what retained alert history can support.

## SCOM notes for performance and reliability

The three numbers are three server-side counts; no alert rows are needed. Results marked *probe* come from a read-only SDK probe against SCOMLAB (SCOM 2022) as an Operations Manager Administrator on 2026-11-20. Its scratch script was not kept.

- **Count API.** Call `OperationalData.GetMonitoringAlertsCount(MonitoringAlertCriteria)` once per number, inside one `UseManagementGroup` callback. It returns one `Int32` through the service's `GetAlertsByCriteriaCount` and transfers no rows. Story 004 already calls it in `CountRaisedAtOrAfter`. The `ManagementGroup` and `PartialMonitoringObjectBase` count overloads are obsolete. [AlertOperations](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs)
- **Criteria.** Build them in `AlertOperations` beside `TimeRaisedAtOrAfter`, from typed values only: `ResolutionState != 255`; the same `AND TimeRaised >= '<yyyy-MM-ddTHH:mm:ss.fff>'`; the same `AND Severity = 2`. `<>` counted the same as `!=` (probe, 31 and 31); C15, SquaredUp and `cookdown-scom-mcp` write `!=`. Property names are case-sensitive: `resolutionstate` throws `ObjectNotFoundException` when the criteria object is built. `Severity = 'Error'` builds, then fails at the count with `UnknownDatabaseException` (probe).
- **Open means not 255, never a list of catalogue states.** Custom state 160 counts as open. By this definition so does 254, a separate system state named Resolved. An alert left on the code of a deleted custom state stays open on that code, which `!= 255` matches; an `IN` list built from the catalogue would drop it. The counts need no catalogue read.
- **Critical means `Severity = 2`.** That is the SDK's `ManagementPackAlertSeverity.Error`, which the console calls Critical and `scom_list_recent_alerts` returns as `Error`. Priority is a separate field (0 Low, 1 Normal, 2 High). The lab's critical fixture rule is Severity 2 with Normal priority. [lab pack](../tests/fixtures/lab/management-packs/Cookdown.Lab.Fixtures.xml)
- **Filters in the count.** C15's record ran the count with state, ID and resolved-time terms only, so severity and raised time were checked only on the C03 fetch. Story 004 now counts by raised time. In the probe, the `Severity = 2` count (1), the raised-time count (5) and a `LastModified` count (6) each matched an in-memory filter of a partial read of the 31 open rows.
- **Raised, not modified.** In the probe, 5 open alerts were raised in the last 24 hours and 6 were modified in them. A `LastModified` term, or a reader's `lastModified` argument (a changed-since filter), answers a different question. [004 spec](../specs/004-recent-alerts/spec.md) [004 research R1](../specs/004-recent-alerts/research.md#r1-both-alert-readers-return-rows-by-last-modified-time-not-time-raised)
- **The cutoff.** Take `DateTime.UtcNow.AddHours(-hours)` with `Kind == Utc`, snap it up with `CeilingToSqlDateTime`, write it in the invariant culture with no zone, and compare inclusively (`>=`). Echo the value applied. Without the snap, the server's rounding moves a bound by up to 2 ms. [004 research R4](../specs/004-recent-alerts/research.md#r4-times-utc-in-utc-out-on-sqls-datetime-grid)
- **Culture.** The server parses the literal. This machine's culture is en-GB, where a default date string is day-first: `'19/11/2026 17:45:01'` built, then failed at the count with `UnknownDatabaseException`, while `'11/19/2026 17:45:01'` was accepted (probe). A day-first date with a day of 12 or less would probably be read as another month, with no error (inference, not run). A trailing `Z` gave the same count on this UTC+0 lab. A non-UTC server is unverified.
- **Cost.** In the probe, a count took 5–8 ms after the first (22 ms on a fresh connection), and the three in sequence took 21–37 ms over five runs. The lab held 68 retained alerts, 31 open. A partial read of the 31 open rows took 71 ms. Earlier prototype samples were 3–8 ms per count. Cost on a large alert table is unverified; no product records estate timings.
- **Not a snapshot.** The three counts are separate calls. An alert opening or closing between them could make the recent or critical count exceed the total in one response (inference). Count each one from SCOM; never derive one from another. Reading the open rows once would be consistent, but it grows with the number of open alerts.
- **Don't copy the products.** None calls the count API. SquaredUp's alert tile counts a fetched list in the browser, and `cookdown-scom-mcp` fetches every match before applying its limit.
- **Caching.** Read fresh. The counts are cheap and alerts are state. The 600-second state cache needs a recorded need, and the lab timings give none. [Constitution](../.specify/memory/constitution.md#architecture-constraints)
- **Timeouts.** The connection sets no SDK send/receive timeout (none in `src`), so a slow count waits for the SDK default. ConnectionCenter sets 15 and 20, units unverified.
- **Visibility.** The caller is the server's one configured SCOM identity, not the MCP client user. What a scoped user role counts is unverified: a filtered count, an error or the full count (C15 I03). In the prototype, scoped account `SCOMS001SCOPED` found no open alerts where the administrator found 25. No in-scope comparison was run.
- **SCOM's own alerts count too**, such as management server alerts and rule-suspension notices, so lab totals move on their own. [016 proof](../specs/016-active-alert-discovery/proof.md)
- **Failure modes.** A bad property name fails when the criteria object is built. A bad literal or value type fails only at the count, so a unit test that only builds criteria misses it. A lookback that passes `DateTime.MinValue` throws `ArgumentOutOfRangeException`, and dates before 1753 are outside SQL `datetime` (server behaviour unverified). Validate the range in the Host before any SDK call. Permission denied and an unreachable service are unverified for this call.

## Suggested lab fixture

- Record the current alert population independently immediately before and after the call. If counts move, requalify the fixture before comparing the tool with the SDK.
- Raise a critical alert with [`Send-LabFixtureEvent.ps1`](../tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1) `-Kind Critical` and a unique `-Message`. For the recent custom-state alert, raise a new `-Kind Warning` alert and set it to 160. For the recently closed alert, raise one inside the window and close it, within 7 days of the run.
- To cross the cutoff without new alerts, pick an open alert raised *A* hours before the run, with *A* not within a few minutes of a whole hour and no other alert raised within an hour of it. `hours` of ⌈*A*⌉ includes it and ⌊*A*⌋ excludes it. Change its owner first, as story 004's `beforeWindow` role does, so its last-modified time falls inside both windows. [Recent alerts fixture](../tests/fixtures/README.md#recent-alerts) [004 research R8](../specs/004-recent-alerts/research.md#r8-fixture-and-test-configuration)
- Raise alerts slowly. SCOM suspended a rule after 50 alerts in 60 seconds. Compare each tool result with independent SDK counts taken just before and after it, not with stored totals. [016 proof](../specs/016-active-alert-discovery/proof.md)

## Acceptance checks

1. Compare the three counts with a stable fixture containing older active alerts, a recent alert in a custom open state, a critical alert and a recently closed alert. Use the existing definition of open (resolution state other than Closed, code 255).
2. Change `hours` so that a still-open fixture alert crosses the raised-time cutoff. Only the count inside the window changes. Check that a closed alert raised inside that window is excluded.

## Questions considered during design

- The `hours` range. Choose a minimum (1, or allow 0) and a maximum: none beyond retention, as for story 004's `since`; ten years, as in `cookdown-scom-mcp`; or a smaller product limit. Also decide whether to accept whole hours only. Each choice needs one named definition.
- Whether critical stays severity only, as the evidence above reads it, or also reports High priority.
- Whether the result echoes the applied cutoff and the effective identity.
- When one of the three counts fails, whether the call returns an error or the counts that succeeded.
