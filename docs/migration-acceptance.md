# First-release candidate verification

The candidate under test is `v0.2.0-candidate.2`, commit `ae4e88075df05a4cb3e775d8079e936700b44cae`. The protected Windows build compiled against the SCOM 2016 SDK, signed the executable, repacked both distributions and exercised both signed payloads. The GitHub release and MCP Registry jobs were skipped. The feature branch stages the wiki under `docs/wiki/`. [Private candidate build](https://github.com/cookdown/SCOM-MCP/actions/runs/46919977309) · [Migration PR](https://github.com/cookdown/SCOM-MCP/pull/20) · [Migration plan and test matrix](migration-plan.md)

## Package identity

| Download or payload | SHA-256 |
| --- | --- |
| `cookdown-scom-mcp.zip` | `822A643845D73DE04B40C643D8C1791ACEBA9435DE12543A83437738A8781C64` |
| `cookdown-scom-mcp.mcpb` | `75D9034E64AE0A12C5D348E1AE4FD7C66CEAD070AEA936BBDB2BCF73CFFA8880` |
| `cookdown-scom-mcp.exe` in both | `7BCC3DD783D718E4FCD74102CE98A91317362D2482971A2247DABEAE6E65BB23` |

On a separate Windows workstation, both downloads matched the checksums. Authenticode identified a valid timestamped signature from Squared Up Ltd on both copies of the executable. Both archives passed the SDK exclusion check.

With access to the private repository, download `release-artifacts` from the candidate run. GitHub reports retention through 2 March 2027 UTC for the archives and 16 December 2026 UTC for the matching `lab-recovery-symbols`. To repeat the signature and stdio checks from the repository root on Windows, use the following commands.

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

The lab host independently verified both archive checksums, both signatures and identical executable hashes. Each payload passed eight offline launch configurations and two invalid-flag checks. When SCOMLab went to sleep, both workstation runners stopped at native SDK preflight. Once the lab resumed, both runners reached the same signed candidate and completed the following comparisons.

| Signed live check | Observed result |
| --- | --- |
| Source SDK reads | 13 passed, 0 failed, 0 fixture gaps. The candidate matched independent SDK observations for identity, management group, counts, management pack lookup and paging, computer inventory and object detail, group membership, effective monitoring, rule and monitor details, alert timeline and read-only action discovery. |
| Saved SDK credential | A unique, session-only Windows Generic Credential authenticated to SCOMLab. The SDK reported the same identity as the explicit credential control. The candidate refused the missing target before creation and after deletion. Explicit credentials took precedence over the missing target when both were supplied. The test verified the temporary entry was absent after cleanup. |
| Least-privilege warehouse reader | All four host modes passed using a non-sysadmin warehouse-reader Windows process and a separate SDK read-only account. Both warehouse-enabled modes returned raw, hourly and daily samples and a valid empty result, with one discovery, four SQL opens and four commands per process. Both disabled modes recorded zero discoveries, opens and commands. SDK performance remained available. |
| Warehouse-denied identity | All four modes passed. Three requests in an enabled process produced three actionable denials with one discovery, one SQL open and zero commands. Disabled modes recorded zero warehouse attempts, and SDK reads remained available. The lab also passed the four modes using alternate SDK credentials. |
| Native SQL parity | 49 candidate timestamps and values matched independent SQL reads over identical UTC bounds. Coverage included raw samples and hourly and daily Average, Minimum and Maximum. Automatic resolution, empty results and truncation passed. |
| SDK service recovery | With Data Access stopped, the signed candidate returned the expected error in about 30 seconds. It recovered in the same process when the service returned. A normal restart also recovered in place. Both scenarios invalidated the prior cursor. Data Access, Configuration and Health Service were running at handback, and an independent signed-candidate connection succeeded. |
| Operator reads | 16 passed, 0 failed and 2 fixture gaps on the signed rerun. An explicit UTC cutoff between a real alert's independently observed raised and modified times proved recent discovery uses time raised. Other passes included recent closed alerts, enriched alert history, knowledge and custom fields, combined filters and paging, object lookup, both health tree views, monitor selection and ordered transitions. The retained history lacked a flapping unit monitor with static top-level health. There was no active maintenance window ending in the next hour at the time of this run. |

The following runners accept the extracted signed executable and its expected SHA-256. Run the warehouse matrix on the lab host under each designated Windows identity. Use the local fixture and credential settings on the lab machines. Keep secret values, raw alert content and machine-specific profiles out of the repository.

| Evidence | Rerun |
| --- | --- |
| SDK source contracts | [Source read checks](../tests/Test-ScomLabSourceReads.ps1) |
| Reconciled operator contracts | [Operator read checks](../tests/Test-ScomLabOperatorReads.ps1) |
| Four host modes, warehouse grants and instrumentation | [Warehouse and catalogue checks](../tests/Test-ScomLabCandidate.ps1) |
| Disposable write and connection-recovery fixtures | [Signed-candidate fixture instructions](../tests/fixtures/README.md#run-against-the-signed-zip-candidate) |
