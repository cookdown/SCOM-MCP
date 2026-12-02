# First-release operator read contracts

These updates apply to the combined host. The numbered donor contracts describe the imported baseline.

## Alert discovery and detail

`scom_find_alerts` defaults to all visible non-Closed alerts of any age and severity. `resolutionState` selects one configured code. `resolutionStates` accepts an array of configured codes. Use either selector. State `255` selects Closed, alone or in an array. `severities` accepts codes `0` (Information), `1` (Warning) and `2` (Critical). Empty arrays apply the corresponding default. `nameContains` matches a literal substring of the alert name. `entityDisplayName` matches the source display name exactly by SCOM's comparison rules. `raisedWithinHours` restricts time raised to the preceding 1–87,600 hours at the start of capture. Filters combine with AND.

```json
{"resolutionStates":[0,255],"severities":[1,2],"nameContains":"Disk","entityDisplayName":"Data volume","raisedWithinHours":48,"limit":25}
```

Results are ordered by `timeRaised` descending, then ID. Each can include `sourcePath` and `owner`. Repeat the original filters with `nextCursor`. Array order and duplicate entries have no effect on scope. The page size can change within 1–200. A different scope returns `cursor_scope_mismatch`. Saved pages retain the original time window, rows and five-minute expiry. The singular selector gives `predicate: "exact"` and `resolutionState`. A list gives `predicate: "selected"` and the normalized `resolutionStates`. With neither selector, `predicate` is `"nonClosed"`.

`scom_list_recent_alerts` retains its absolute `since` argument and includes Closed alerts. Its default is the previous 24 hours. Both tools use time raised. `lastModified` reflects the most recent alert edit.

`scom_get_alert` takes the canonical `id` from either search. It returns the alert, its structured `source` and the `raisedBy` monitor or rule with available pack details. Additional metadata includes category, time added and resolved, last modifier, resolver and ticket ID when available.

| Argument | Default | Result and SDK reads |
| --- | --- | --- |
| `includeContext` | `true` | `context` has captured data and a truncation flag. `false` leaves its column out of the partial read. |
| `includeCustomFields` | `false` | `customFields` has populated `customField1` to `customField10` keys. The columns travel in the same partial alert read. |
| `includeHistory` | `false` | `history` has at most 200 newest audit entries with UTC time, actor, comments, state, owner and ticket where available. `historyTruncated` signals more rows. Requires a full SDK alert lookup and an audit history fetch. |
| `includeKnowledge` | `false` | `knowledge` has Markdown, original format, language and a truncation flag when an article exists. Requires a workflow element lookup and knowledge fetches. It tries the host UI culture and `en-US`. |

The `unavailable` field reports missing or inaccessible requested parts when the base alert can still be read. [Baseline alert detail](../specs/005-alert-details/contracts/scom_get_alert.md) · [Baseline discovery](../specs/016-active-alert-discovery/spec.md)

## Estate search and health

`scom_find_objects` searches all visible monitored objects. `nameContains` matches a literal substring in display name, internal name or path. `pathContains` tests the path alone. `className` accepts an exact internal or display name first and falls back to a literal substring. `includeDerived` defaults to `true`. With `false`, the result must have one of the selected classes among its most-derived classes. `healthStates` accepts codes `0` (Uninitialized), `1` (Success), `2` (Warning) and `3` (Error). `inMaintenanceMode` accepts `true` or `false`. The reply provides `objects`, `matchedClasses`, `count`, `limit` and `truncated`. The default limit is 50, with range 1–500. If truncated, narrow by path or class. Objects with the same display name have distinct IDs and can have different paths or full names. Pass the desired ID as `objectId` to `scom_get_object` or as `entity` to the tools below.

`scom_get_object_health_tree` remains the canonical trace of stored Warning and Error branches and follows unhealthy dependency roll-ups to other objects. [Baseline tree](../specs/023-get-object-health-tree/spec.md)

`scom_get_health` shows the selected object's local Health Explorer hierarchy. It accepts `entity` as an object ID, name, path or FQDN. Ambiguous names return candidate IDs. Nodes are depth-first with the root at depth `0`. The default omits Success branches and counts them in `prunedBranches`. `includeHealthy: true` includes them. `maxDepth` defaults to 10 and accepts 0–50. The node limit defaults to 50 and accepts 1–500. `stateAvailable` distinguishes absence of stored state from a pruned healthy tree. `depthLimitReached` and `nodeLimitReached` identify budget cutoffs separately.

`scom_get_state_changes` reads stored transitions per monitor on one `entity`, newest first. `monitorId` selects an exact GUID, such as a monitor alert's `raisedBy.id`. `monitorNameContains` selects a literal case-insensitive substring of a monitor's internal or display name. Use either selector, including for a recovered monitor. With neither, the tool examines monitors currently outside Success. `withinHours` defaults to 168 and accepts 1–87,600. The event limit defaults to 50 and accepts 1–500. Each transition names the monitor and old and new health and operational states. The reply gives `monitorsExamined`, `monitorsWithoutHistory`, `monitorLimitReached` if more than 20 monitors matched and `eventLimitReached` if there are more matching events than returned. SCOM grooming controls retained operational history. `scom_get_timeline` continues to show time-correlated activity and top-level health changes. [Baseline timeline](../specs/009-object-timeline/spec.md)

## Maintenance

`scom_list_maintenance` keeps one row per visible maintenance flag, including recursively affected objects. Windows identify the SDK `monitoringObjectId` and give their start, scheduled end, last change, reason, user and any comments. Coverage is visible in the returned objects. The SDK window record has no traversal depth field.

`nameContains` filters display name, internal name and path. `endingWithinHours` accepts 1–87,600. When supplied, `total` counts matching objects whose current window is scheduled to end in that interval. The tool reads matching windows before applying `limit`, excludes rows without a window and sorts earliest end first. Without this filter, the newest maintenance changes are returned first and `windowFound: false` can signal a window that ended during the scan. The default limit is 25 and accepts 1–200. [Baseline maintenance](../specs/006-maintenance-overview/contracts/scom_list_maintenance.md)

## Acceptance cases

Run `tests/Test-ReconciledOperatorReads.ps1 -HostExecutable <candidate-exe>` to check read-only exposure, input schemas, alert detail defaults and validation offline.

Run `tests/Test-ScomLabOperatorReads.ps1 -HostExecutable <candidate-exe> -ExpectedSha256 <verified-executable-hash> -OutputPath <local-results-file>` for the live read checks. The default environment uses `SCOM_LAB_SETTINGS` as the path to private JSON with `managementServer` and optional `runAsUser`, `SCOM_MG_PASSWORD` for that account and `SCOM_SDK_PATH` for native SDK binaries. The script uses the same SCOM identity to gather native evidence and to query the candidate. It reports only the executable digest, timestamp and named check results. Record absent fixtures as gaps. Run the console and tracing checks below separately where needed.

| Capability | Fixture and check |
| --- | --- |
| Alert discovery | Keep an old active alert edited recently and a recently raised Closed alert. Verify the former in the active query and its exclusion from the recent-raised query. Verify the latter in the recent and state `255` queries. Combine raised window, name, source, severities and multiple state codes on at least two alerts. With `limit: 1`, require distinct IDs and the original capture time on continued pages. Changing any filter must yield `cursor_scope_mismatch`. |
| Alert detail | Compare a monitor alert and a rule alert against the native workflow and pack IDs. On an alert with an audit comment, populated custom field, usable context and product knowledge, compare the enriched response with native values and check omitted parts. In an SDK trace, verify separate history and knowledge reads only when enabled. |
| Estate search | Find a shared display name across two paths or classes. Require distinct IDs and open each via `scom_get_object`. Require truncation at `limit: 1`. Compare `includeDerived: true` and `false` with a known base/derived pair. Verify health and maintenance predicates against native state. |
| Local and dependency trees | Compare an unhealthy monitor ID, state and depth with Health Explorer. Check Success branches with `includeHealthy: true` and pruning by default. Force a budget cutoff with `limit: 1` or `maxDepth: 0`. On a dependency roll-up, verify a member appears in the canonical tree beyond the selected object's local hierarchy. |
| Monitor transitions | Use a flapping monitor whose object's top-level health stays constant. Compare its ID, UTC timestamps and old/new states with Health Explorer. Repeat after it recovers using its monitor ID, and force the event limit. |
| Ending maintenance | Compare recursive and one-level coverage, reason, user and scheduled end with the console. Use a shared name fragment for a window ending inside the requested interval and one ending outside it. Require the nearer window only, with accurate matching total and truncation at the selected limit. |

### PR 21 fixture verification

On 2 December 2026 a synthetic computer's hosted operating system held its root in Error. The computer's own SDK event monitor then changed from Success to Error at 21:29:38.977 UTC and back to Success at 21:30:08.990 UTC. Native SDK history placed the root in Error before both events and recorded zero root transitions between them. The first cycle on the newly discovered monitor had an Uninitialized departure, so the test used the subsequent full reversal.

Pass the synthetic computer's GUID as `-FlappingObjectId` to [Test-ScomLabOperatorReads.ps1](../tests/Test-ScomLabOperatorReads.ps1) to verify a particular setup. With that option the check requires a qualifying native leaf and root history on that object. Both the merged host and PR 21 matched the native leaf event IDs, UTC timestamps and states. Both passed all 19 operator checks, including the positive ending-soon maintenance case. [Populated maintenance results](../specs/006-maintenance-overview/research.md#populated-scomlab-timing)

At handback the seven maintenance targets had regained their recorded Healthy state. SCOM showed zero active maintenance windows and zero open alerts on the two disposable objects. Both disposable objects were removed after their monitors recovered.
