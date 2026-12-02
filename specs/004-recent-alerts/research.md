# Research: list recent alerts (story 004)

**Reader**: the implementer. Each entry is a decision the plan relies on, with the evidence behind it. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

Evidence sources: the prototype (`src/Cookdown.Scom.Adapter/Alerts/`, and its lab integration tests); Cookdown's SCOM code on this machine (`cookdown-scom-mcp`, `cookdown-ConnectionCenter`, `saas-scom-connector`); and reflection over the SCOM SDK assemblies on this machine (`Microsoft.EnterpriseManagement.OperationsManager` 7.1.10226.0, 2026-11-18).

## R1. Both alert readers return rows by last-modified time, not time raised

- **Finding**: `GetMonitoringAlertReader(criteria, null)` and `GetPartialMonitoringAlertReader(criteria, null, ...)` return rows in `LastModified` order, newest first. The prototype established this in the lab: `FirstAlertsInManagementGroup` ("Rows keep the SDK's order, `LastModified` newest first (Runtime)") and `PartialAlertsInManagementGroupTests.Last_modified_from_with_the_cap_returns_the_most_recently_changed_rows_first` ("the reader has no other order"). Reflection finds no sort or query-options type for alerts, and `MonitoringAlertCriteria` is a filter only.
- **Consequence**: the domain handoff's suggested read ("read `limit + 1` rows to detect truncation") returns the `limit` most recently **modified** alerts in the window. Sorting those by time raised looks right but is the handoff's main trap in a new place: when the window holds more than `limit` alerts, an old alert that was touched recently pushes out a newer one. It breaks FR-009. Story 004's tests do not catch it (the over-limit test checks count, flag and order only), so the design must get it right without a test to lean on.
- **The other half of the trap**: the readers' `lastModified` argument is a changed-since filter. It stays `null`. The window goes in the criteria as `TimeRaised >= '...'`.

## R2. Getting the newest `limit` alerts with a bounded read: narrow the window by counting

**PR 21 amendment, 2026-12-02.** The original search below finds the latest qualifying second. The output needs only the newest rows. A lower bound whose count is already `limit` or `limit + 1` contains the entire answer. Stop there, read all qualifying rows and apply the same raised-time/ID sort. Otherwise continue narrowing to a one-second interval so a dense tie is read in full. Carry the observed lower-bound count into the reader sizing and retain the 10,000-row guard during enumeration to cover concurrent arrivals. Computing the midpoint backwards from the whole-second upper bound ensures progress even when the caller supplied a fractional lower bound. The future-date guard still runs for every over-limit window. No alert results are cached.

### SCOMLab timing

On 2026-12-02 we timed Release builds of the merged code (`997b563`) and the patch, from the same workstation against the same SCOMLab management server. Each process used the same SDK, identity and warehouse-disabled mode. We used the UTC cutoff `2026-11-18T00:00:00Z` throughout. The window held 55 alerts. Two passes per build ran in baseline–patch–patch–baseline order, with eight warm samples per process. Timings cover the raw stdio request through receipt of the response line, excluding client-side JSON parsing and model time.

| Warm median, 16 samples per build | Merged main | PR 21 |
| --- | ---: | ---: |
| Newest alert | 137.92 ms | 70.67 ms |
| Newest 25 alerts | 145.31 ms | 100.03 ms |
| All 55 alerts, limit 200 | 31.05 ms | 31.02 ms |
| Default alert detail | 18.05 ms | 17.65 ms |
| Connection check | 7.27 ms | 7.39 ms |
| Tool listing sent explicitly over stdio | 1.52 ms | 1.52 ms |

The ordered alert ID digests matched in every run. A separate source-host pass at the same cutoff gave warm medians of 148.18, 141.29 and 31.99 ms for limits 1, 25 and 200 respectively (eight samples). The native-SDK operator suite also compared the bounded results with its independently sorted rows and checked the older alert edited inside the recent window. To repeat, run [Measure-ScomLabLatency.ps1](../../tests/Measure-ScomLabLatency.ps1) with `-HostExecutable`, the same `-Since` and `-WarmSamples 8` for each build. Pass `-SourceHost` for the donor. Iteration zero is the first call to each operation and is excluded from the warm median.

The timing run's first default alert-detail call followed three recent-alert queries. It took 35–37 ms on main and 96–100 ms on the patch. To isolate that observation, we opened the same fixed alert immediately after the connection check in four fresh processes per build. This time main took 373–407 ms and the patch took 377–391 ms. First-use latency depends on the preceding workload here. These runs do not establish a change to the alert-detail path. Use `-FirstAlertId` on the timing script to repeat this control.

### Original search and rationale

- **Decision**: count first, and narrow the window with counts only when it holds more than `limit` alerts.
  1. `N = GetMonitoringAlertsCount(TimeRaised >= since)`.
  2. If `N <= limit`, the cut-off is `since`.
  3. If `N > limit`, find the latest whole second `C` at or after `since` for which `GetMonitoringAlertsCount(TimeRaised >= C) >= limit`, by bisection between `since` (known to have at least `limit`) and an upper bound of the call time plus one day (checked once to have fewer than `limit`; if not, return an error). The bisection stops when the two bounds are one second apart; the cut-off is the lower bound.
  4. Read every alert with `TimeRaised >= cutoff` through the partial reader (R3), sort by `TimeRaised` descending then `Id` ascending, and keep the first `limit`.
  5. `truncated` is true when `N > limit` or the read returned more than `limit` rows.
- **Why it is correct**: the alerts at or after the cut-off are exactly the newest alerts in the window, plus at most one second's worth of extra rows. Because fewer than `limit` alerts were raised after `C + 1 s`, every one of the newest `limit` is at or after `C`. The sort happens on the full sub-window, so the reader's own order no longer matters.
- **Bound**: the final read holds fewer than `limit` rows plus the alerts raised within one second. The reader is opened with `BufferSize` from 100 to 10,000 (the prototype's runtime limits) and read at most 10,000 rows. More than that, which needs thousands of alerts raised in the same second, returns an `error` naming the cause instead of reading on.
- **Cost**: one count when the window is not truncated (the happy path). When it is, about 18 more counts for a 24-hour window (bisection over 48 hours at one-second steps; about 26 for a year). Each is a server-side count with no rows returned. Alerts raised during the search only add rows above the cut-off, which the sort handles.
- **Alternatives rejected**:
  - Read the whole window and sort in memory (the prototype's `AlertsInManagementGroup` does this, but refuses when the count is over its bound). Correct, but memory grows with the window, which FR-016 forbids.
  - Stream the reader in its last-modified order and stop once a row's `LastModified` is older than the `limit`-th newest `TimeRaised` seen. One reader and no extra counts, but it rests on two things nobody has proven: that the order is guaranteed (it is only observed), and that `LastModified >= TimeRaised` for every alert. `TimeRaised` comes from the agent's clock, so clock skew can break the second.
  - Read `limit + 1` rows and sort them (R1: wrong alerts when truncated).
  - Refuse when `N > limit` (spec: out of scope; the tool truncates and flags).

## R3. The read: the partial reader, with two columns the prototype did not prove

- **Decision**: `OperationalData.GetPartialMonitoringAlertReader(criteria, null, properties)` with these `MonitoringAlertProperty` fields: `Id`, `Name`, `Parameters`, `Severity`, `Priority`, `ResolutionState`, `TimeRaised`, `MonitoringObjectDisplayName`, `IsMonitorAlert`, `LastModified`. Each appears once. Rows come back as `IDictionary<MonitoringAlertProperty, object>`. The reader is disposed on every path.
- **Rationale**:
  - The constitution prefers `Partial*` reads, and this reader returns only these columns instead of full `MonitoringAlert` objects.
  - `LastModified` is required: without it the server refuses the query with "ORDER BY items must appear in the select list" (prototype, Runtime). The tool returns it anyway.
  - `Parameters` is requested but not returned: without it, `Name` is the stored template for a parameterised alert. With it, `Name` is the formatted name, matching the by-ID read (prototype `AlertColumn.Name`, Runtime).
  - `Severity` and `Priority` come back as numbers (0 to 2). They are named with the SDK enums `ManagementPackAlertSeverity` (`Information`, `Warning`, `Error`) and `ManagementPackWorkflowPriority` (`Low`, `Normal`, `High`), as the prototype does. An unknown number is returned as its digits. These are fixed SDK values, not management group configuration.
- **Risk, and the blocking condition**: `TimeRaised` and `MonitoringObjectDisplayName` exist on `MonitoringAlertProperty` (reflection), but they are not in the prototype's closed list of 26 columns that were proven live. If the partial reader refuses either, or returns it empty, the happy path fails with an `error`. That is the spec's named blocking condition ("the partial reader cannot return a needed field"): record it and stop for a scope decision. The fallback the owner would decide on is the full reader `GetMonitoringAlertReader(criteria, null)` with the same narrowing (prototype C03 `FirstAlertsInManagementGroup`, proven live).
- **Alternatives rejected**: the full reader from the start (loads every alert property; the constitution says prefer partial). `GetMonitoringAlerts(criteria, null)` (a list with no reader, so no bound on the read).

## R4. Times: UTC in, UTC out, on SQL's datetime grid

- **SCOM always stores and returns alert times in UTC, but the SDK hands them back with `DateTimeKind.Unspecified`.** Code that treats an `Unspecified` value as local time (for example `ToUniversalTime()`, or a serialiser that assumes local) shifts it by the machine's offset, and the error is invisible on a UTC+0 machine such as the lab. Validated in Cookdown's own SCOM code, which forces the kind to UTC in each place it reads SCOM times:
  - `saas-scom-connector`, `SquaredUp.ScomConnector/Transforms/DataTypeTransformer.cs` (`FormatDateTime`): comment "If it's coming from SCOM, then DateTimeKind.Unspecified is actually UTC", then `new DateTime(date.Ticks, DateTimeKind.Utc)`.
  - `cookdown-ConnectionCenter`, `Cookdown.ConnectionCenter.Core/Models/ServiceNow/ScomAlertForSnow.cs` (`CreateServiceNowDate`): `DateTime.SpecifyKind(alertDate, DateTimeKind.Utc)` when the kind is `Unspecified`, before formatting `TimeRaised` and `LastModified`.
  - `cookdown-scom-mcp`, `src/Cookdown.Scom.Mcp/Tools/AlertTools.cs` (`ToRecord`): `DateTime.SpecifyKind(alert.TimeRaised, DateTimeKind.Utc)` and the same for `LastModified`.
  - The prototype, `Cookdown.Scom.Adapter/Alerts/Alert.cs` (`AsUtc`), with a lab test showing the mapped `TimeRaisedUtc` equals the fixture's UTC time.
- **Decision**:
  - Every time read from SCOM goes through one private helper in `AlertOperations` that forces the kind to UTC: `Unspecified` becomes `Utc` with `DateTime.SpecifyKind` (ticks unchanged), `Utc` is kept, and `Local` (not seen from SCOM, but possible in principle) is converted with `ToUniversalTime()`. The helper carries a comment saying why: SCOM's times are UTC, the SDK returns them as `Unspecified`, and Cookdown's connectors make the same correction. `ToUniversalTime()` is never called on an `Unspecified` value.
  - Criteria literals are formatted from a `DateTime` whose `Kind` is `Utc` (R10). Anything else is a programming error and throws.
  - `since` is snapped **up** to the SQL `datetime` grid (whole milliseconds ending in 0, 3 or 7) before use. The echoed `since` is that snapped value. Cut-offs from the bisection are whole seconds, which are already on the grid.
- **Rationale**: SQL rounds a literal to `datetime` precision before comparing (prototype `AlertCriteriaText`, Runtime: an alert stored at `.633` is included by `>= '.634'`). Stored times already lie on the grid, so snapping `since` up to the next grid value applies "raised at or after `since`" exactly. The lab runs at UTC+0, so a local-time mistake would pass there unnoticed (spec: reported unverified); doing it right in code, in one commented place, is the only protection.
- **Serialisation**: `DateTime` values with `Kind` `Utc` serialise through `System.Text.Json` as ISO 8601 with a `Z` suffix, which FR-006 requires. The happy-path test checks the `Z`.

## R5. Inputs: parsed and checked in the Host, before SCOM

- **Decision**: the tool method takes `string? since` and `int? limit`.
  - `limit`: `null` gives 25; outside 1 to 200 returns `error`.
  - `since`: `null` gives the call time minus 24 hours. Otherwise it must end in `Z` or a `±hh:mm` offset, and parse with `DateTimeOffset.TryParse` (invariant culture); it is then converted with `.UtcDateTime`. A missing offset or a parse failure returns `error`. The error text names the input and the expected form, so a client can correct it.
  - No SDK call is made for an invalid input (FR-005).
- **Rationale**: a `string` parameter keeps parsing under our control. A `DateTime` parameter would leave the time zone of an offset-less value to the JSON deserialiser, which is the trap the spec names. Refusing rather than clamping keeps the echoed `limit` honest.
- **Alternatives rejected**: a `DateTimeOffset` parameter (the deserialiser accepts offset-less strings as local time); clamping `limit` (silently answers a different question).

## R6. Shapes: Core types, and where the state name comes from

- **Decision**: Core `Alerts/` gains three immutable types, set through constructors, with no SDK types and no JSON attributes:
  - `RecentAlert`: `Guid Id`, `string Name`, `string Severity`, `string Priority`, `ResolutionStateRef ResolutionState`, `DateTime TimeRaised`, `DateTime LastModified`, `string Source`, `bool IsMonitorAlert`.
  - `ResolutionStateRef`: `int Code`, `string? Name`.
  - `RecentAlertList`: `DateTime Since`, `int Limit`, `bool Truncated`, `IReadOnlyList<RecentAlert> Alerts`.
  `IAlertOperations.GetManagementGroupAlerts(DateTime sinceUtc, int limit)` returns `RecentAlertList`. The Host's tool result `RecentAlertsResult` (in `Tools/AlertTools.cs`) has `since`, `limit`, `truncated`, `alerts` and `error`, each left out when null.
- **State names**: `AlertOperations` calls its own `GetResolutionStates()` (story 003's cached catalogue) once per call, builds a code-to-name lookup, and names each row from it. A code not in the catalogue gives a null `Name`, which the MCP SDK's JSON settings (`WhenWritingNull`, story 003 R2) leave out, so the wire shows `{ "code": n }` with no `name` (FR-011). No static table, no per-alert SDK call.
- **Rationale**: the Adapter design calls the result `AlertList`; `RecentAlertList` says what this one holds, and the design lists result types as open. A separate `ResolutionStateRef` keeps the wire shape to exactly `{ code, name }` (FR-007); reusing story 003's `ResolutionState` would add `isSystem`. Serialisation is camelCase through the MCP SDK's defaults, as story 003 proved in the lab (`code`, `name`, `isSystem` came out as expected).
- **Alternatives rejected**: one Host-only result type mapped from SDK values (puts SDK knowledge in the Host); reusing `ResolutionState` (wrong shape); a generic `AlertList` for future filters (Principle V).

## R7. No caching of alerts

- **Decision**: `GetManagementGroupAlerts` reads SCOM on every call and stores nothing. It reads the resolution-state catalogue through the existing cached method.
- **Rationale**: the constitution forbids caching state. The catalogue is configuration and stays cached as story 003 built it (FR-017).

## R8. Fixture and test configuration

- **Decision**: both scripts read `.claude/expected-recent-alerts.json` (git-ignored):

  ```json
  {
    "since": "2026-11-18T09:00:00.000Z",
    "alerts": {
      "customState": "<guid>",
      "trapOlder": "<guid>",
      "trapNewer": "<guid>",
      "beforeWindow": "<guid>"
    }
  }
  ```

  The happy path also reads story 003's `.claude/expected-resolution-state.json` for the custom code and name. A missing file, key, or a value of the wrong form stops the script with exit 1 before Claude Code starts (FR-022).
- **Rationale**: the same pattern as story 003 (R7 there): a file an unattended agent can read, beside the profiles, with a name that does not match `scom-*.json`. `since` sits with the fixture because the before-window alert's role depends on it.
- **How the owner can build the fixture** (any method works; this one uses the console only): pick `since`. Before it, raise or find one alert (before window). After it, raise trap older, then trap newer, then the custom-state alert, or reuse one alert for two roles. Then, in this order: change trap newer (for example add an owner); change trap older (for example set the custom state on it, if it is also the custom-state alert); change the before-window alert. Read each alert's raised and last-modified times from the console for the proof (SC-003). Rule-raised alerts from a test rule are easiest; the prototype's lab used SDK event 9001 for this.
- **Grooming**: closed alerts groom after about 7 days in this lab. Keep the fixture alerts open (any state but Closed) or run the tests within days of building it.

## R9. Prompts and how the scripts read results

- **Decision**:
  - Happy path: "Call the scom_list_recent_alerts tool once with since set to `<since>` and limit set to 200, then report its result."
  - Over limit: "Call the scom_list_recent_alerts tool once with since set to `<since>` and limit set to 2, then report its result."
  The `<since>` value is the configured window start, which is not sensitive. The harness forces the single allowed tool, and the scripts check the echoed `limit` and `since`, so a model that passes other arguments fails mechanically.
- **Redaction** (FR-023, amended 2026-11-18): none in the story scripts. The labs are isolated and synthetic, so alert names, sources, IDs and the custom state name are printed and saved locally; the shared `Save-McpTestResult.ps1` redacts only passwords and secret keys and refuses to write the profile's password.
- **Notes recorded** (for the proof, not assertions): happy path `{ rowCount, sinceEchoed }`; over limit `{ rolesReturned }`, the fixture roles among the 2 rows, so the proof can say whether the 2 match the newest 2 of the happy path when the runs are close together.

## R10. Building the criteria: SCOM's expression text, from a small typed builder

- **What the SDK offers** (reflection and an offline run against `Microsoft.EnterpriseManagement.OperationsManager` 7.1.10226.0, 2026-11-18):
  - `MonitoringAlertCriteria` has one public constructor, `(string criteria)`, taking SCOM's criteria expression language. Its base `QueryCriteria<T>` has only non-public constructors. There is no public way to pass SCOM's XML criteria for alerts, and no SDK criteria builder for alerts.
  - The constructor parses the expression on the client into SCOM's XML criteria (`urn:dal-query`), readable from `CriteriaXml`. A time literal passes through unchanged as text: `TimeRaised >= '2026-11-18T09:00:00.003'` becomes `<Predicate><Property>TimeRaised</Property><Operator>GreaterThanOrEqual</Operator><Literal>2026-11-18T09:00:00.003</Literal></Predicate>`, and a trailing `Z` stays a `Z`. So the time is interpreted on the server, not by the SDK client.
  - Every Cookdown and SquaredUp codebase on this machine builds the expression text: `cookdown-scom-mcp` through its `AlertCriteria` builder (allow-listed property names, apostrophe doubling, `LIKE` escaping, UTC time literals); the prototype through `AlertQuery` and `AlertCriteriaText` (typed filters, UTC only, SQL grid snapping); Cookdown's `MPCore` and SquaredUp's connectors by string concatenation.
- **Decision**: build the expression text from typed values only, in one private method of `AlertOperations`: `TimeRaisedAtOrAfter(DateTime utc)` returns `TimeRaised >= '<yyyy-MM-ddTHH:mm:ss.fff>'`, formatted with the invariant culture, and throws unless `utc.Kind` is `Utc`. Both the counts and the read use it. No text from the caller ever reaches the expression: `since` is parsed to a `DateTime` in the Host (R5) and only the formatted value goes in.
- **Literal form**: no `Z`, as the prototype used in the lab (its grid-snapping tests ran on this form). SCOM's alert times are stored in UTC, so an unmarked literal is compared as it stands. Whether the management server would shift a literal ending in `Z` into its own local time cannot be tested in a UTC+0 lab, so the plan avoids the question rather than relying on either answer; the proof lists it under unverified.
- **Rationale**: the expression language is the only public way in, so a builder is the right defence against bad literals and injection. One term with one typed input needs one method, not a builder type (Principle V). The first story that adds a caller-supplied filter (severity, owner, name and so on, all out of scope here) should adopt a builder like `cookdown-scom-mcp`'s `AlertCriteria`, with its allow-list and escaping, and record that in its own plan.
- **Alternatives rejected**: passing XML criteria (no public constructor for alerts); a general criteria builder class now (no second term or caller-supplied value in this story); string interpolation inline at each call site (the count and the read would each format the time, and two copies can drift).
