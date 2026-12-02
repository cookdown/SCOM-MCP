# Building a SCOM test lab

**Reader**: whoever builds a new lab for the story proofs, or rebuilds part of the current one. [The fixture guide](../README.md) holds each story's selection criteria and local files. This page holds what the lab itself must contain and how to set it up.

A new lab needs the roles below. Record its names under ignored `tests/fixtures/local/` and use an ignored local MCP profile. Keep run output and local setup out of version control.

## What the lab must contain

### Machines

| Role | Current lab | Why the stories need it |
|---|---|---|
| Management server, SCOM 2022 | `SCOM01` | Everything. The Operations console with its SDK goes on the test machine. |
| Domain controller agent, Windows Server 2016 or later | `DC01` | 005, 007, 008: the AD pack's DNS servers monitor, kept unhealthy, raises the monitor alert. Story 007's object is its domain controller role. |
| Agent with the Party Checkout endpoint | `AGENT01` | 005, 008: the lab rule's alert. |
| Two more agent computers, not management servers | `SQL01`, `AGENT02` | 006: one goes into Recursive and one into OneLevel maintenance. Story 004's alerts were raised on them too. |
| SQL Server, with its database engine and a native-mode Reporting Services instance, on one of those agents | `SQL01` | 012: the performance counters fixture, its Reporting Services instance, operating system, engine and `master` database. Keep the computer out of maintenance during story 012's runs, so end story 006's windows first. |
| Test machine | — | Operations console, PowerShell 7.5 or later, the .NET SDK, Claude Code. |

### Accounts

- **Account B**: the account the MCP server and the scripts connect as (`SCOM_USERNAME` and `SCOM_PASSWORD` in the profile). It must read everything. For the setup scripts and the story 006 and 008 fixture scripts, it must also be able to import packs, change unsealed packs, set maintenance, add resolution states and insert connector data. The fixture setup was exercised with the Operations Manager Administrator role. Keep the account name in the ignored local profile.

### Management packs

Microsoft packs, from the Microsoft download catalogue. They are not in this repository.

| Pack | Version in the current lab | Needed for |
|---|---|---|
| Windows Server Operating System (`Microsoft.Windows.Server.Library`, `.2016.Discovery`, `.2016.Monitoring`) | 10.1.2.2 | the AD pack's dependencies, agent health, and 012's operating system memory counters |
| Windows Server Process and Port Monitoring (`Microsoft.Windows.Server.2016.ProcessPortMonitoring`) | Record the installed version | 019: process subscription rules and their effective Enabled winners |
| Active Directory Domain Services 2016 and above (`Microsoft.Windows.Server.AD.2016.Discovery`, `.Monitoring`, `.Class.Library`) | 10.0.2.4 | 005, 007, 008. The story 008 fixture expects an English product article on the DNS servers monitor, stored in the sealed monitoring pack. A different version may change the knowledge text: the fixture script records it again. |
| SQL Server on Windows (`Microsoft.SQLServer.Core.Library`, `Microsoft.SQLServer.Windows.Discovery`, `.Monitoring`) | 7.12.1619.0 | 012: the database engine, its databases and resource pool, and their performance collection. With these packs the computer contains the engine but doesn't host it. |
| SQL Server Reporting Services (`Microsoft.SQLServer.ReportingServices.Core.Library`, `.Windows.Discovery`, `.Windows.Monitoring`) | 7.10.4.0 | 012: the Reporting Services instance and its memory counters |

The current lab also has the IIS and DNS Server packs, and the SQL Server packs' views and dashboards. No story uses them.

The Cookdown fixture packs are in [`management-packs/`](management-packs/). The first two were exported from the current lab on 2026-11-19. `Cookdown.Lab.AlertActions` was written in this repository for story 011 and imported from here:

| Pack | Version | What it holds | Used by |
|---|---|---|---|
| `Cookdown.Lab.Party.Checkout` | 1.0.0.0 | The endpoint, discovered from a registry marker on an agent. The rule `Rule.Event`, which alerts on event 9710 with `{n}` placeholders in its description. An availability monitor driven by a failure marker. A service and component groups. | 005, 008 |
| `Cookdown.Lab.Fixtures` | 1.0.1.0 | SDK-inserted computers, operating systems, disks and workbench objects. Rules that alert on SDK events 9001 to 9003, a two-state monitor on 9100 and 9101, and scope groups. | the prototype's fixtures, and building alert fixtures such as story 004's |
| `Cookdown.Lab.AlertActions` | 1.0.0.0 | A copy of the prototype's Q09 recovery pack under this repository's names: the unhosted class `Cookdown.Lab.AlertActions.Target`, a two-state monitor on SDK events 9601 and 9600 with an on-demand detection that never matches, a disabled diagnostic, a disabled resetting recovery, a disabled diagnostic-chained recovery and one harmless agent task. Nothing in it starts a process or runs a script. | 011 |

The export leaves out story 008's knowledge article in `Cookdown.Lab.Party.Checkout`. That story's fixture script adds it ([below](#story-fixtures)). `Cookdown.Lab.Knowledge` is not here either, because the same script creates it.

Prototype experiment packs in the current lab (`Cookdown.Lab.Q*`, `Cookdown.Lab.A09.*`, `Cookdown.Lab.Fixtures.Actions`, the sealed `Cookdown.Lab.Fixtures.Library`, `SCOMLab.Lab.Overrides`) are not needed by any story and were not exported.

## Setting up a new lab

Run the SCOM steps from the repository root on the test machine, inside the SCOM launcher, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set. Every script first prints what it would do and changes nothing. Add `-AllowLabWrite` to apply. The setup scripts (steps 2 to 4, and `-Register`, `-Unregister`, `-Fail` and `-Clear` in step 5) are safe to run again: what already exists is left alone. **The two event scripts are not**: each run of `Send-LabFixtureEvent.ps1`, or of `Set-PartyCheckoutEndpoint.ps1 -RaiseEvent`, raises a new alert or adds to an alert's repeat count. That changes the alert's last-modified time, so it can break story 004's ordered roles or story 005's recorded alerts. Run them only while building those fixtures.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\<script>.ps1 -ManagementServer <server> }
```

1. **Install SCOM and agents.** Install the management server and push agents to the four machines. Import the Microsoft packs above and wait until DC01's domain controller role is discovered.
2. **Fixture packs**: `Install-LabFixturePacks.ps1`. It checks that every pack the fixture packs reference is installed, then imports any that are missing or older. Importing over an older version removes anything added to that pack in the lab, such as story 008's rule article ([below](#updating-the-exported-packs)).
3. **Resolution states**: `Set-LabResolutionStates.ps1`. It adds custom states 160 `Cookdown.Lab.Fixtures.Investigating` and 161 `Cookdown.Lab.Fixtures.Parked`, which live in the database, not in a pack. When `tests/fixtures/local/expected-resolution-state.json` is missing, it writes it with state 160 (stories 003 and 004).
4. **Fixture objects**: `Add-LabFixtureObjects.ps1`. It sets up the `Cookdown.Lab.Fixtures.Connector` connector and inserts the computers, operating systems, disks and workbench objects.
5. **Party Checkout endpoint**: on the agent that will hold it (AGENT01 today), in an elevated 64-bit Windows PowerShell, copy and run [`Set-PartyCheckoutEndpoint.ps1`](scripts/Set-PartyCheckoutEndpoint.ps1):
   ```powershell
   .\Set-PartyCheckoutEndpoint.ps1 -Register A -AllowLabWrite
   # about 2 minutes later, once "Checkout API" is discovered on the agent:
   .\Set-PartyCheckoutEndpoint.ps1 -RaiseEvent -EventKey 'checkout-test-1' -AllowLabWrite
   ```
   The event raises story 005's rule alert. `-Fail` and `-Clear` drive the endpoint's availability monitor. `-Unregister` also removes any failure marker, so registering again starts healthy.
6. **DC01's monitor alert**: the AD pack's `Network Adapters DNS Servers Monitor` must be unhealthy, and its alert open, for stories 005, 007 and 008. The monitor counts the DNS servers set on DC01's network adapters that answer a ping, and warns when there are fewer than its threshold of 2. In the current lab, DC01 has one DNS server, which answers, so the monitor stays in Warning ([alert details fixture](../README.md#alert-details)). A new single-DC lab with one DNS server is likely to show the same alert with no change. If it doesn't, leave DC01 with one responding DNS server, or add an address that does not answer. **Not scripted.** Check the alert stays open before recording story 005's fixture.
7. **Story fixtures**: record or build each story's local file, in the order below.

### Story fixtures

| Story | Local file | How it is made |
|---|---|---|
| 003 | `expected-resolution-state.json` | step 3, or by hand from the catalogue |
| 004 | `expected-recent-alerts.json` | by hand from lab alerts that fit [the roles](../README.md#recent-alerts). To build them on purpose, raise alerts with [`Send-LabFixtureEvent.ps1`](scripts/Send-LabFixtureEvent.ps1) (a new `-Message` gives a new alert), then change their owner or resolution state in the order the roles need. That builder is not scripted yet. |
| 005 | `expected-alert-details.json` | by hand from the open alerts of steps 5 and 6 ([criteria](../README.md#alert-details)) |
| 006 | `maintenance-fixture-targets.json` (by hand), then `expected-maintenance.json` | [`Set-MaintenanceFixture.ps1`](../../../specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1) |
| 007 | `expected-object-details.json` | by hand with [story 007's probe](../../../specs/007-object-details/quickstart.md) |
| 008 | `expected-workflow-details.json` | [`Set-KnowledgeFixture.ps1`](../../../specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1). It also creates `Cookdown.Lab.Knowledge` and adds the two articles. |
| 009 | `expected-object-timeline.json` | [`Set-TimelineFixture.ps1`](../../../specs/009-object-timeline/tests/Set-TimelineFixture.ps1) `-Phase Start`, then `-Phase Finish` once its 5-minute window has ended. It makes the five entries on `Cookdown.Lab.Fixtures.Computer01` and records them with [`Get-TimelineFixture.ps1`](../../../specs/009-object-timeline/tests/Get-TimelineFixture.ps1). Make it within 12 hours before the run. |
| 010 | `expected-update-alert.json` | [`Set-UpdateAlertFixture.ps1`](../../../specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1), run as account B. `-Phase Object` inserts the story's kept object `Cookdown.Lab.010.UpdateAlert` (`Cookdown.Lab.Fixtures.Workbench`) through the fixture connector, once. `-Phase RuleAlert` raises a fresh rule alert before each happy run; `-Phase MonitorAlert` and `-Phase End` bracket the development checks. |
| 011 | `expected-alert-actions.json` | [`Set-AlertActionsFixture.ps1`](../../../specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1), run as account B. `-Phase Object` inserts the story's kept object `Cookdown.Lab.011.AlertActions` (`Cookdown.Lab.AlertActions.Target`) through the fixture connector, once. `-Phase Alert` raises the monitor alert once the object is 15 minutes old, and finds it, with no lab write, while it stays open. Run it before each happy run. |

## Scripts

### Representative read-only candidate check

Use [Test-ScomLabSourceReads.ps1](../../Test-ScomLabSourceReads.ps1) with an absolute path to the extracted host and its verified executable SHA-256. It reads `SCOM_LAB_SETTINGS` and `SCOM_SDK_PATH` and uses the protected `SCOM_MG_PASSWORD` when the settings name an SDK account.

```powershell
pwsh -NoProfile -File tests/Test-ScomLabSourceReads.ps1 -HostExecutable <absolute-exe-path> -ExpectedSha256 <exe-sha256>
```

The check compares one representative live case per imported read area with native SDK observations, including early management pack pages and the enabled settings of one object. It writes a sanitized JSON summary and reports missing fixtures as gaps. The story proofs still apply for descendant inventory, unavailable agent data, scoped permission and override precedence, knowledge articles, other timeline sources, and recovery. This check performs no lab writes.

| Script | Runs on | Writes |
|---|---|---|
| [`Install-LabFixturePacks.ps1`](scripts/Install-LabFixturePacks.ps1) | test machine | imports the packs in `management-packs/` |
| [`Set-LabResolutionStates.ps1`](scripts/Set-LabResolutionStates.ps1) | test machine | resolution states 160 and 161; the story 003 local file when it is missing |
| [`Add-LabFixtureObjects.ps1`](scripts/Add-LabFixtureObjects.ps1) | test machine | the fixture connector and its objects |
| [`Send-LabFixtureEvent.ps1`](scripts/Send-LabFixtureEvent.ps1) | test machine | one SDK event: a warning, critical or parameterised alert, or the monitor's unhealthy or healthy state |
| [`Set-PartyCheckoutEndpoint.ps1`](scripts/Set-PartyCheckoutEndpoint.ps1) | the endpoint's agent | the local registry marker, the event source and event 9710 |

`LabSetup.Common.ps1` holds the connection and guard helpers that the test-machine scripts share. A build or a test script never runs any of these.

**Verified** on 2026-11-19 against the current lab, as account B:
- **Plan and write modes**: in both, the three setup scripts (`Install-LabFixturePacks.ps1`, `Set-LabResolutionStates.ps1` and `Add-LabFixtureObjects.ps1`) found every pack, state, connector and object already in place, and changed nothing. `Send-LabFixtureEvent.ps1` always sends its event in write mode.
- **A real event**: `Send-LabFixtureEvent.ps1 -Kind Healthy` sent event 9100 to `Cookdown.Lab.Fixtures.Computer01`, which was already healthy. SCOM recorded the event, and the object's health and open alerts did not change.
- **The unknown-object guard** printed `FAIL` and exited 1.
- **Object and event construction**: the code that builds the connector objects and the SDK event ran once in a separate scratch session, without committing. The scripts reach that code only when something is missing.
- **`Set-PartyCheckoutEndpoint.ps1` state handling**: a copy pointed at a scratch `HKCU` key, with event-source creation stubbed out, ran register, fail, unregister, clear and the guards in order. Each step left the marker values as described.

**Not verified**:
- inserting objects, importing packs and adding states on an empty lab;
- an alert-raising event;
- `Set-PartyCheckoutEndpoint.ps1` on a real agent: the HKLM key, the event source and event 9710.

The first new lab is their test.

**Checks for a new lab:**
- **The import's read-back**: on story 011's first import of `Cookdown.Lab.AlertActions`, `Install-LabFixturePacks.ps1` printed `FAIL read-back` straight after a successful import, because SCOM did not yet list the new pack. Running it again printed `PASS`. A first import on a new lab may need the same second run.
- **Raising the event too early**: after `-Register`, the agent may not run the event rule until its new configuration arrives, which can be later than discovery. An event written before that is not collected. If no alert appears, raise the event again. Event 1210 in the agent's Operations Manager log shows that new configuration has arrived.
- **The S001 scope group**: `Cookdown.Lab.Fixtures.S001.ScopeGroup` needs an object, and a scoped user role, that no script creates, so it stays empty. No story uses it.
- **Story 001**: this guide leaves out story 001's needs, a second account (A) and Claude Desktop. See [story 001](../../../specs/001-mcp-studio-base/spec.md).

## Updating the exported packs

Importing a fixture pack over an older version in a lab replaces the whole unsealed pack. For `Cookdown.Lab.Party.Checkout`, that removes story 008's rule article, because the file here leaves it out. Run [`Set-KnowledgeFixture.ps1`](../../../specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1) again after any such import, before story 008's tests.

When a fixture pack changes in the lab, raise its version in the lab, then export it again:

```powershell
Get-SCOMManagementPack -Name Cookdown.Lab.Party.Checkout | Export-SCOMManagementPack -Path <folder>
```

The export is UTF-16. Save it here as UTF-8, and remove story 008's `KnowledgeArticles` block from `Cookdown.Lab.Party.Checkout`.
