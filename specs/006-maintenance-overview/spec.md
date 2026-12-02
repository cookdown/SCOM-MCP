# Feature Specification — 006 What's in maintenance now

**Created** 2026-11-18

**Input**: owner's story 006 prompt (2026-11-18): an operator asks "what's in maintenance right now?" across the whole management group and gets every object currently in maintenance, with its current window and the IDs needed for follow-up questions, through a new read-only tool `scom_list_maintenance` (working name; the plan confirms it). Builds on stories 001 to 005. Governed by constitution 1.4.0.

## Goal

An operator asks what is in maintenance now and gets every object in the management group whose maintenance flag is set, each with its object ID, name, path and class, and its current window's start, scheduled end, reason, comments, user and last change. **Pass**: the fixture's OneLevel computer comes back with its recorded comment and scheduled end, the Recursive computer and its recorded hosted object come back, the fixture's clear object does not, and a call with `limit` 2 returns exactly 2 rows marked truncated with the true total. **Fail**: anything else.

## Clarifications

### Session 2026-11-18

- Q: What are the `limit` default and maximum? → A: 25 by default, from 1 to 200, matching story 004.
- Q: One row per object in maintenance, rows grouped by identical window, or a scan of top-level classes only? → A: One row per object.
- Q: Should a row say which schedule started its window? → A: No. Matching running schedules to targets is a later story.
- Q: When more objects are in maintenance than `limit`, which objects should the tool return? → A: The most recently changed: read every flagged object in one scan, sort by when its maintenance last changed (newest first, then display name, then ID), and read windows for the first `limit` only.
- Q: Should window times be written as UTC with `Z`, though SCOM returns them with no time zone marked? → A: Yes, UTC with `Z`, the same as stories 004 and 005. The server's time zone (MT-TZ-01) is listed as unverified in the proof.
- Q: How should the lab's maintenance setup be put in place? → A: By a committed fixture script that the agent building or updating the feature runs on demand, never on every build. Either lab agent computer may be put into maintenance for testing. The script starts the windows, checks them in SCOM, and records the values the tests read.
- Q: Should the maintenance fixture script refuse to use the computer that hosts the alert fixtures for stories 004 and 005? → A: Yes. It refuses any computer that raises an alert recorded in the 004 or 005 local fixture files (AGENT01 in the current lab). *Superseded below: story 004's fixture alerts are raised on SQL01 and AGENT02, so this guard would refuse both fixture computers.*
- Q: With AGENT01 excluded, which computers should the fixture use? → A: SQL01 and AGENT02, keeping the two-computer layout: Recursive on SQL01 (computer A), OneLevel on AGENT02 (computer B). The owner confirms maintenance does not affect SQL01's other uses.
- Q: Story 004's fixture alerts are raised on SQL01 and AGENT02. How should the maintenance fixture avoid disturbing them? → A: By sequencing, not by a computer guard. The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs unless that story changes the maintenance area (FR-011). The alert-fixture guard is dropped.

## Domain handoff

- **Expert's starting reference** — One server-side scan for the flag: `EntityObjects.GetObjectReader<PartialMonitoringObject>(new MonitoringObjectGenericCriteria("InMaintenanceMode = 'True'"), options)`, with `ObjectQueryOptions` set to `DefaultPropertyRetrievalBehavior.None`. The scan reads every flagged object, but none that is clear, so it can be sorted on `MaintenanceModeLastModified` and counted. (C08 capped the read at `limit + 1`; this story reads the whole flagged set by owner decision.) Then `PartialMonitoringObject.GetMaintenanceWindow()` once for each returned row, which throws `ObjectNotFoundException` when there is no window. The scan was validated as C08 `FindInMaintenanceMode` (prototype review) and the window read as C23 ActiveMaintenanceWindow. Both are summarised in prototype design notes (`maintenance-operations-table.md`). The SDK has no bulk window read: `IAdministrationService.GetMaintenanceModeInfoCurrent` takes one object ID. `Get-SCOMMaintenanceMode` takes the same route without the filter (see Likely mistake). The class name comes from the class lookup story 005 already makes. The builder may investigate leaner calls with `tools/scom/Invoke-ScomPowerShell.ps1` and record a better one in the plan, with the evidence.
- **Fixture** — Maintenance overview, to be added to [`tests/fixtures/README.md`](../../tests/fixtures/README.md) by this story. Two lab agent computers are used; the owner allows both to be put into maintenance for testing. In the current lab they are SQL01 and AGENT02, and their names come from local configuration. Other stories' fixtures may be raised on these computers; that is safe because of the sequencing rule in FR-011. The fixture script (FR-011) sets up:
  - computer A (SQL01) in **Recursive** maintenance, with one object it hosts recorded. A Recursive start on SQL01 previously flagged 33 objects, which stays below the highest `limit`;
  - computer B (AGENT02) in **OneLevel** maintenance, with a recorded comment and scheduled end;
  - one object hosted by computer B recorded as **not** in maintenance.

  The clear object shows both that OneLevel did not spread and that the scan does not over-include. In total at least 3 objects are in maintenance, and fewer than the highest `limit`. Values are read back from SCOM, not from the tool, and recorded in `tests/fixtures/local/expected-maintenance.json`.
- **Expected result** — A list of rows, one per object in maintenance, each with the object's `id`, display name, path, class and its window. Computer B's `window.comments` and `window.scheduledEndTime` equal the recorded values. Computer A and its recorded hosted object are both present as separate rows. The clear object is absent. The result also carries `total` and `truncated`.
- **Likely mistake** — *The full sweep.* "What's in maintenance?" can be answered by reading every object in the management group and asking each one for its window. `Get-SCOMMaintenanceMode` does exactly that when run with no `-Instance`: it reads every object (`Id like '%'`), then makes one window call per object. The intended behaviour is to let SCOM filter on the flag first and read windows only for the rows returned.

  Also:
  - *One server is many rows.* A Recursive start gives every contained object its own window, and nothing marks a window as inherited: one start on the agent SQL01 gave 33 objects.
  - *Last-modified is not the start.* `MaintenanceModeLastModified` and the window's last-modified time record the last change (start, extend or stop). The start is the window's start time.

## User Scenarios & Testing

1. **Happy path** — Given the fixture, when the happy-path script calls `scom_list_maintenance` once with `limit` set to the highest allowed value, then:
   - the result has no `error` and `truncated` is `false`;
   - `total` equals the number of rows;
   - every row has an object `id` and either a `window` or `windowFound: false`;
   - computer B's row (OneLevel) has `window.comments` and `window.scheduledEndTime` equal to the recorded values;
   - computer A's row (Recursive) and its recorded hosted object's row are both present;
   - the clear object, hosted by computer B, is absent.
2. **Named failure path: more objects than the limit** — Given the same fixture, when the over-limit script calls `scom_list_maintenance` once with `limit` 2, then:
   - the result has no `error`;
   - it holds exactly 2 rows, with `truncated: true` and a `total` of at least 3;
   - the 2 rows' `maintenanceLastModified` values do not increase down the list.

## Functional Requirements

- **FR-001** — The server exposes `scom_list_maintenance`, read-only, idempotent and not open-world, returning structured content. It takes one optional input, `limit`, an integer.
- **FR-002** — `limit` (owner's values, product policy, not a verified technical limit): omitted means **25**; a given `limit` is from **1 to 200**, chosen per call. A `limit` outside the range returns an `error` without reaching SCOM. The default and the maximum each have one named definition in the owning code, used wherever they are enforced or described.
- **FR-003** — One row per object whose maintenance flag is set. Rows are not grouped, and objects in maintenance only because a containing object was put in Recursive maintenance appear as their own rows.
- **FR-004** — On success the result is `{ "limit", "total", "truncated", "objects": [ { "id", "displayName", "path", "class": { "id", "displayName" }, "maintenanceLastModified", "windowFound", "window": { "startTime", "scheduledEndTime", "reason", "comments", "user", "lastModified" } } ] }`.
  - `total` is the number of objects the scan found with the flag set.
  - `maintenanceLastModified` is when the object's maintenance last changed (start, extend or stop). It is not when the object went into maintenance.
  - `truncated` is `true` exactly when `total` is greater than the number of rows.
  - `reason` is SCOM's reason name (for example `PlannedOther`).
  - Times are written as UTC ISO 8601 with `Z`. SCOM returns window and last-modified times with no time zone marked, and they are read as UTC, never converted from local time.
  - `path` is left out when SCOM has none.
  - `class.displayName` is left out when the class cannot be read.
  - Rows are ordered by `maintenanceLastModified`, newest first, then `displayName`, then `id`. When the list is truncated, the rows returned are the first `limit` of the whole flagged set in that order.
- **FR-005** — The scan asks SCOM to filter on the maintenance flag. It reads every flagged object, and MUST NOT read objects that are not in maintenance. The tool makes at most one window read per returned row, so at most `limit` window reads per call. It reads nothing per object other than the window, and looks up each distinct class once per call.
- **FR-006** — When an object has the flag set but its window read finds none (for example, maintenance ended between the scan and the read), the row keeps its object fields, sets `windowFound: false` and leaves out `window`. This is not an `error`.
- **FR-007** — Rows carry no schedule link. A window holds no schedule ID, and the tool reads no schedules.
- **FR-008** — Any failure (no connection, missing SDK, or the scan throws) returns an `error` and no `objects`, as `scom_list_recent_alerts` does. It is never an MCP error.
- **FR-009** — Comments, user and names are SCOM data. They appear only as result values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup`, materialises the result inside the callback, and caches no maintenance state. Only the class lookup may be cached.
- **FR-010** — The two scripts are committed as `specs/006-maintenance-overview/tests/test-maintenance-happy.ps1` and `test-maintenance-over-limit.ps1`. They:
  - run through `tests/Invoke-McpTest.ps1` unchanged;
  - decide from structured results only;
  - read fixture values from `tests/fixtures/local/expected-maintenance.json`, exiting non-zero without starting Claude Code when the file is missing.

  A passing run writes its redacted summary under `specs/006-maintenance-overview/tests/results/`. Each script also exits non-zero, without starting Claude Code, when the recorded windows end less than 15 minutes from now.
- **FR-011** — Fixture script, committed as `specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1`.
  - **When it runs:** only when the agent building or updating the feature runs it, through `tools/scom/Invoke-ScomPowerShell.ps1`. It is never run by a build or by the test scripts. It runs only when called with an explicit switch allowing a lab write.
  - **Targets:** it takes the agent computers' names from local configuration. It refuses any target that is a management server or gateway. A refusal stops the script before any write and names the computer and the reason.
  - **Reuse before writing:** for each computer, when the computer already has this fixture's window (identified by its comment) with at least 60 minutes left, the script reuses it. Otherwise, when the computer is clear, it starts a two-hour window: Recursive on computer A, OneLevel on computer B. When the computer is in someone else's maintenance, it stops without changing it.
  - **Validation:** after starting, it reads SCOM back and checks that:
    - both computers and A's recorded hosted object are flagged;
    - B's recorded hosted object is clear;
    - B's window has the comment and end that were sent;
    - the flagged total is at least 3 and below the highest `limit`.

    Only when every check holds does it write `tests/fixtures/local/expected-maintenance.json`. Otherwise it exits non-zero, saying which check failed.
  - **Cleanup:** an `-End` switch ends this fixture's windows (Recursive on A, OneLevel on B) and leaves other maintenance alone.
  - **Sequencing:** The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs. A later story re-runs story 006's scripts only when it changes the maintenance area, and then sets up and ends the fixture within that story.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The over-limit script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — The proof identifies the scripts to regenerate results. It states the model, the Claude Code version, the effective identity, the SDK reads chosen and the number of window reads made in each run.

  It marks as unverified:
  - a flagged object with no window;
  - overlapping windows (only the first is returned);
  - the server's time zone for window times (MT-TZ-01);
  - an unreadable class;
  - comments at SCOM's 1000-character limit;
  - restricted-role identities;
  - estates larger than the lab;
  - the connection and missing-SDK failures. Story 003's verified result covers that path for the connection itself.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts have run. Timebox: half a day. The first blocking condition stops the work for a scope decision. Likely ones:
- the fixture script cannot start or read back maintenance on the agent computers under the lab identity;
- the reader does not accept the `InMaintenanceMode` criteria under account B;
- the scan cannot return `MaintenanceModeLastModified` for the objects it finds.

## Out of scope

- Maintenance on named objects or groups, window history, schedules (list, detail or link), and when the flag was first set.
- Grouping contained objects under the object that was put into maintenance, or scanning only top-level classes (candidate later stories).
- Starting, extending or ending maintenance through the MCP server, and any other write by a tool. The fixture script's lab writes are test setup, not a tool.
- Running the fixture script from a build or a test script.
- Health, availability or alerts for the objects returned.
- Changes to existing tools or the test harness.
- Restricted-role identities and clients other than Claude Code.

## Decisions

- 2026-11-18 (owner): the route is the server-side flag scan plus one window read per returned row, not the cmdlet's full sweep.
- 2026-11-18 (owner): `limit` ships at 25 by default, from 1 to 200, with a per-call override.
- 2026-11-18 (owner): one row per object; no grouping and no class-scoped scan in this story.
- 2026-11-18 (owner): no schedule link in this story.
- 2026-11-18 (owner): either lab agent computer may be put into maintenance for testing. A committed fixture script does it on demand when the agent building or updating the feature calls it, never on every build, and validates the result before the tests use it.
- 2026-11-18 (owner): the fixture never uses a computer that hosts the story 004 or 005 alert fixtures, so a 006 run cannot break their re-runs. *Superseded by the next decision.*
- 2026-11-18 (owner): sequencing replaces the alert-fixture guard. The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs unless that story changes the maintenance area (FR-011).
- 2026-11-18 (owner): the fixture computers are SQL01 (Recursive) and AGENT02 (OneLevel). Maintenance on SQL01 during tests is acceptable.
