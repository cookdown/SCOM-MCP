# First-release candidate verification

## Candidate 3 project consolidation

`v0.2.0-candidate.3` is the namespace revision at `d5049778f0e455a685e777abe153d3aaa4385147`. The projects are `CookdownCommunity.Scom.Mcp.Core`, `CookdownCommunity.Scom.Mcp.Adapter` and `CookdownCommunity.Scom.Mcp.Host`. Core targets both .NET Standard 2.0 and .NET 10. The .NET Framework host still launches as `cookdown-scom-mcp.exe`. [Candidate build](https://github.com/cookdown/SCOM-MCP/actions/runs/46930173368) · [Core CI and lint](https://github.com/cookdown/SCOM-MCP/actions/runs/46930173355)

The Release solution built with zero warnings, and all 80 Core tests passed. The merged .NET Standard Core preserves all 36 exported types and all 461 public or protected member signatures of the original Community Core, including its alert DTOs. The live alert-detail contracts with the same class names are in `CookdownCommunity.Scom.Mcp.Core.Alerts.Details`. Their MCP field names and schemas are unchanged.

The protected SCOM 2016 build signed and verified the ZIP and MCPB. Each contains only the two first-party DLLs `CookdownCommunity.Scom.Mcp.Core.dll` and `CookdownCommunity.Scom.Mcp.Adapter.dll` alongside the host and its dependencies. Both copies of the executable have a valid timestamped Squared Up Ltd signature. Comparing the two signed candidates across all four modes found identical server instructions, tool names, descriptions, annotations, input and output schemas, and help after accounting for the version and ordering of sets. The modes exposed 24, 23, 26 and 25 tools respectively.

| Candidate 3 artifact | SHA-256 |
| --- | --- |
| ZIP | `E1954A219BA8BC970E6C1275C9D42D251D594C0D0D97A7FAB62E40470D46ECA3` |
| MCPB | `8886B76B370BC6118B87EEC765243566164EFD8792DB40BD5DBD99994D664174` |
| Executable in both archives | `B4FDB1B511F85CE141B9A1EC9E66B194E0C3C260C8DAEAE95F65497A0A691624` |

### Restored SCOMLab checks on 2 December 2026

The signed candidate passed **13 of 13 SDK checks** after the lab returned. The runner verified the executable hash and compared identity, management group and overview, pack lookup and paging, inventory, object and group detail, effective monitoring, workflow detail, an alert timeline event and read-only action discovery with independent native observations. [SDK comparison runner](../tests/Test-ScomLabSourceReads.ps1)

The operator runner recorded **17 passed, 0 failed and 1 fixture gap**. It verified the previously missing case of a unit monitor flapping while top-level health stayed at Warning or Error. It also verified that a recently edited alert raised outside the last 24 hours was excluded from recent alerts. The candidate and native SDK agreed that zero maintenance windows ended in the next hour. Positive maintenance details and name filtering still require a matching active window on this build. [Operator comparison runner](../tests/Test-ScomLabOperatorReads.ps1)

The queued and in-flight warehouse cancellation regression passed on this binary using a controlled SQL pre-login. The replacement request reached the listener in 13 ms. The process answered named help and closed normally after two connection attempts and zero SQL commands. [Cancellation runner](../tests/Test-SignedWarehouseCancellation.ps1)

A separate live SDK smoke test started one process per launch mode. Each connected, returned recent alerts, and advertised the expected tools (24 default, 23 warehouse disabled, 26 writes enabled, 25 both switches). All four processes exited normally. SDK calls alone produced zero warehouse discoveries, SQL opens or SQL commands in every mode.

For the live warehouse recheck, the workstation's native SDK successfully discovered the configured SQL server and database. A single integrated SQL connection to that target timed out before authentication. In a separate signed-host test, one warehouse call returned a connection-timeout error in 15.9 seconds. It logged one discovery, one SQL open attempt and zero commands. A recent-alert SDK read then succeeded in the same process. Candidate 3's allowed and denied SQL profiles and native SQL parity therefore require a lab-side run. Candidate 2's 12-run matrix, 49 matched warehouse values and audited write/restart tests are recorded below.

## Candidate 2 full lab acceptance

SCOMLab verified `v0.2.0-candidate.2`, commit `ae4e88075df05a4cb3e775d8079e936700b44cae`, on 2 December 2026. The protected Windows build compiled against the SCOM 2016 SDK, signed the executable, repacked both distributions and exercised both signed payloads. This evidence covers the packages built before the projects and namespaces were unified under `CookdownCommunity.Scom.Mcp`. The GitHub release and MCP Registry jobs were skipped. The feature branch stages the wiki under `docs/wiki/`. [Private candidate build](https://github.com/cookdown/SCOM-MCP/actions/runs/46919977309) · [Migration PR](https://github.com/cookdown/SCOM-MCP/pull/20) · [Migration plan and test matrix](migration-plan.md)

## Package identity

| Download or payload | SHA-256 |
| --- | --- |
| `cookdown-scom-mcp.zip` | `822A643845D73DE04B40C643D8C1791ACEBA9435DE12543A83437738A8781C64` |
| `cookdown-scom-mcp.mcpb` | `75D9034E64AE0A12C5D348E1AE4FD7C66CEAD070AEA936BBDB2BCF73CFFA8880` |
| `cookdown-scom-mcp.exe` in both | `7BCC3DD783D718E4FCD74102CE98A91317362D2482971A2247DABEAE6E65BB23` |

On a separate Windows workstation, both downloads matched the checksums. Authenticode identified a valid timestamped signature from Squared Up Ltd on both copies of the executable. Both archives passed the SDK exclusion check.

With access to the private repository, download `release-artifacts` from the candidate run. GitHub reports retention through 2 March 2027 UTC for the archives and 16 December 2026 UTC for the matching `lab-recovery-symbols`. To repeat the signature and stdio checks on Windows, run the following commands from a checkout of the candidate commit above so the scripts match the package layout.

```powershell
gh run download 46919977309 --repo cookdown/SCOM-MCP --name release-artifacts --dir artifacts/candidate-2
./packaging/Test-SignedBundle.ps1 -Version 0.2.0-candidate.2 -ArtifactDirectory artifacts/candidate-2
```

## Build and client checks

| Check | Observed result |
| --- | --- |
| Unit tests and lint | 80 of 80 Core tests passed locally. GitHub Actions passed the Core build, tests and workflow/script lint. |
| Packaged stdio contract | Each archive passed eight launch configurations covering all four host modes, MCPB boolean expansion and precedence when a warehouse opt-out was already set. The tests exercised offline discovery, help, direct calls to hidden tools and a positive control for the warehouse diagnostic. |
| Tool counts in the signed executable | Default 24, warehouse disabled 23, writes enabled 26, both switches 25. |
| Warehouse cancellation | The signed host received MCP cancellation for a queued call and for an in-flight SQL pre-login on a controlled loopback listener. A subsequent call reached SQL pre-login in 10 ms while the original socket remained held. The same process answered named help and exited normally. This test recorded two SQL opens and zero commands. Successful reads against SQL Server are covered in the lab matrix. [Cancellation regression](../tests/Test-SignedWarehouseCancellation.ps1) |
| ZIP installation | On temporary client configurations, the four launch modes each passed for Claude Code and Claude Desktop. A forced registration failure restored the existing Code configuration. The restored Desktop backup successfully launched its previous mode. Missing SDK Runtime, removal and SDK exclusion checks passed. |
| MCPB client configuration | The published MCPB 2.1.2 resolver produced the expected arguments for the defaults and all four checkbox combinations. The signed server launched successfully with each. ZIP and MCPB registration testing made 15 catalogue launches. The register/rollback tests used a Code CLI substitute and an isolated credential store. They do not exercise a native Desktop UI. |
| Rollback to the published release | The published v0.1.2 ZIP matched the release checksum and GitHub asset digest. Both versions had valid, timestamped signatures. An isolated client launched the original seven tools, then 25 tools with both candidate switches, then the same seven original tools. Restoring the saved configuration byte for byte restored the original path, arguments and executable SHA-256 `9090C9B3901717898CDFA4BA0E76B40F9D4C8212315944300A4E984DCAFE5684`. [Previous release](https://github.com/cookdown/SCOM-MCP/releases/tag/v0.1.2) |
| Native Claude Code | Claude Code 2.1.334 registered the exact signed executable in an isolated profile. Both `claude mcp list` and `claude mcp get` reported Connected for default and warehouse-disabled launches. A separate stdio discovery with the registered arguments returned 24 and 23 tools respectively. |

[Signed archive check](../packaging/Test-SignedBundle.ps1) · [Packaged host modes](../tests/Test-HostModes.ps1) · [Registration test and rerun instructions](027-package-script.md#combined-release-package-checks)

## SCOMLab

The build workstation reached the SCOMLab management service on TCP 5724 and authenticated through the installed SDK. The lab separately established one SDK read-only identity denied warehouse access and a non-sysadmin warehouse reader without independent SDK access. The matrix uses those identities to distinguish the Windows principal used for integrated SQL from the identity used for SDK operations.

The lab host independently verified both archive checksums, both signatures and identical executable hashes. Each payload passed eight offline launch configurations and two invalid-flag checks. When SCOMLab went to sleep, both workstation runners stopped at native SDK preflight. After the lab resumed, all 12 mode/profile combinations passed. The workstation runners also verified the signed executable against independent native SDK observations.

| Signed live check | Observed result |
| --- | --- |
| Source SDK reads | 13 passed, 0 failed, 0 fixture gaps. The candidate matched independent SDK observations for identity, management group, counts, management pack lookup and paging, computer inventory and object detail, group membership, effective monitoring, rule and monitor details, alert timeline and read-only action discovery. |
| Saved SDK credential | A unique, session-only Windows Generic Credential authenticated to SCOMLab. The SDK reported the same identity as the explicit credential control. The candidate refused the missing target before creation and after deletion. Explicit credentials took precedence over the missing target when both were supplied. The test verified the temporary entry was absent after cleanup. |
| WinRM launch | Both the ZIP and MCPB executables connected through the secure WinRM relay. Remote hash verification and read-only catalogues passed. The lab used its existing Negotiate route. Kerberos was unavailable on the launching host. |
| Least-privilege warehouse reader | All four host modes passed using a non-sysadmin warehouse-reader Windows process and a separate SDK read-only account. Both warehouse-enabled modes returned raw, hourly and daily samples and a valid empty result, with one discovery, four SQL opens and four commands per process. Both disabled modes recorded zero discoveries, opens and commands. SDK performance remained available. |
| Warehouse-denied identity | All four modes passed. Three requests in an enabled process produced three actionable denials with one discovery, one SQL open and zero commands. Disabled modes recorded zero warehouse attempts, and SDK reads remained available. The lab also passed the four modes using alternate SDK credentials. |
| Native SQL parity | 49 candidate timestamps and values matched independent SQL reads over identical UTC bounds. Coverage included raw samples and hourly and daily Average, Minimum and Maximum. Automatic resolution, empty results and truncation passed. |
| SDK service recovery | With Data Access stopped, the signed candidate returned the expected error in about 30 seconds. It recovered in the same process when the service returned. A normal restart also recovered in place. Both scenarios invalidated the prior cursor. Data Access, Configuration and Health Service were running at handback, and an independent signed-candidate connection succeeded. |
| Opt-in writes and audit | In each write-enabled mode, a separate disposable alert received one approved comment and its target ran one fixed event-only recovery. Native SCOM audit contained exactly one comment and one recovery result per target. Changed, expired and reused confirmations were refused. Expiry used a same-user DPAPI-protected copy of an issued token with an expired timestamp. The restricted SCOM account could not update alerts. Its diagnostic confirmation reported `submissionUnknown`, and an independent native lookup found zero diagnostic result rows for the restricted attempts. |
| Write read-back after restart | A benign marker task succeeded before a Data Access restart. The same MCP process recovered, found that run and refused a repeat confirmation. The independent SDK query counted exactly one task row. The tested restart followed the initial submission. |
| Operator reads | 16 passed, 0 failed and 2 fixture gaps on the signed rerun. An explicit UTC cutoff between a real alert's independently observed raised and modified times proved recent discovery uses time raised. Other passes included recent closed alerts, enriched alert history, knowledge and custom fields, combined filters and paging, object lookup, both health tree views, monitor selection and ordered transitions. The retained history lacked a flapping unit monitor with static top-level health. There was no active maintenance window ending in the next hour at the time of this run. |
| Follow-up fixture checks | The lab separately exercised an isolated maintenance window and verified the edited and recently closed alert reads on the disposable fixtures. |
| Lab handback | Both disposable alerts closed and their targets were removed. The original fixture retained its baseline. The lab removed temporary test tasks and logon rights, verified all SCOM services were running and made a fresh signed-candidate connection as a reader. |

### Coverage limits

Candidate 2's retained history contained no example of a unit monitor flapping while its object's top-level state stayed constant. The restored-lab candidate 3 run above verified this case. The registration tests exercised the MCPB resolver and actual executable. The native Claude Desktop installation UI remains unverified. WinRM used Negotiate.

Cancellation was verified over MCP against a controlled SQL pre-login, including a second queued request. The live warehouse parity runs completed normally. The restart test exercised read-back after successful submission. A fault between SCOM accepting a write and the SDK returning its acknowledgement remains unverified. A restricted diagnostic returned `submissionUnknown`. No result row appeared. This follows the donor's rule that the SDK may submit before a subsequent read fails. Follow the documented lookup before considering another run. [Action submission contract](../specs/022-execute-scom-action/spec.md) · [Operator guidance](wiki/Execute-Action.md)

### Rerun

The following runners accept the extracted signed executable and its expected SHA-256. For candidate 2, use the runners from the candidate checkout and the matching debug symbols for debugger-driven checks. Run the warehouse matrix on the lab host under each designated Windows identity. Use the local fixture and credential settings on the lab machines. Keep secret values, raw alert content and machine-specific profiles out of the repository.

| Evidence | Rerun |
| --- | --- |
| SDK source contracts | [Source read checks](../tests/Test-ScomLabSourceReads.ps1) |
| Reconciled operator contracts | [Operator read checks](../tests/Test-ScomLabOperatorReads.ps1) |
| Four host modes, warehouse grants and instrumentation | [Warehouse and catalogue checks](../tests/Test-ScomLabCandidate.ps1) |
| Disposable write and connection-recovery fixtures | [Signed-candidate fixture instructions](../tests/fixtures/README.md#run-against-the-signed-zip-candidate) |
