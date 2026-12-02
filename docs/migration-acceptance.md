# First-release candidate verification

The candidate under test is `v0.2.0-candidate.2`, commit `ae4e88075df05a4cb3e775d8079e936700b44cae`. The protected Windows build compiled against the SCOM 2016 SDK, signed the executable, repacked both distributions and exercised both signed payloads. The GitHub release and MCP Registry jobs were skipped. The feature branch stages the wiki under `docs/wiki/`. [Private candidate build](https://github.com/cookdown/SCOM-MCP/actions/runs/46919977309) · [Migration PR](https://github.com/cookdown/SCOM-MCP/pull/20) · [Migration plan and test matrix](migration-plan.md)

## Package identity

| Download or payload | SHA-256 |
| --- | --- |
| `cookdown-scom-mcp.zip` | `822A643845D73DE04B40C643D8C1791ACEBA9435DE12543A83437738A8781C64` |
| `cookdown-scom-mcp.mcpb` | `75D9034E64AE0A12C5D348E1AE4FD7C66CEAD070AEA936BBDB2BCF73CFFA8880` |
| `cookdown-scom-mcp.exe` in both | `7BCC3DD783D718E4FCD74102CE98A91317362D2482971A2247DABEAE6E65BB23` |

On a separate Windows workstation, both downloads matched the checksums. Authenticode identified a valid timestamped signature from Squared Up Ltd on both copies of the executable. Both archives passed the SDK exclusion check.

## Build and client checks

| Check | Observed result |
| --- | --- |
| Unit tests and lint | 80 of 80 Core tests passed locally. GitHub Actions passed the Core build, tests and workflow/script lint. |
| Packaged stdio contract | Each archive passed eight launch configurations covering all four host modes, MCPB boolean expansion and precedence when a warehouse opt-out was already set. The tests exercised offline discovery, help, direct calls to hidden tools and a positive control for the warehouse diagnostic. |
| Tool counts in the signed executable | Default 24, warehouse disabled 23, writes enabled 26, both switches 25. |
| ZIP installation | On temporary client configurations, the four launch modes each passed for Claude Code and Claude Desktop. A forced registration failure restored the existing Code configuration. The restored Desktop backup successfully launched its previous mode. Missing SDK Runtime, removal and SDK exclusion checks passed. |
| MCPB client configuration | The published MCPB 2.1.2 resolver produced the expected arguments for the defaults and all four checkbox combinations. The signed server launched successfully with each. ZIP and MCPB registration testing made 15 catalogue launches. The register/rollback tests used a Code CLI substitute and an isolated credential store. They do not exercise a native Desktop UI. |

[Signed archive check](../packaging/Test-SignedBundle.ps1) · [Packaged host modes](../tests/Test-HostModes.ps1) · [Registration test and rerun instructions](027-package-script.md#combined-release-package-checks)

## SCOMLab

The build workstation reached the SCOMLab management service on TCP 5724 and authenticated through the installed SDK. The lab separately established one SDK read-only identity denied warehouse access and a non-sysadmin warehouse reader without independent SDK access. The matrix uses those identities to distinguish the Windows principal used for integrated SQL from the identity used for SDK operations.

Before signing, the local build passed 13 source read checks and 14 operator checks against SCOMLab. Four operator scenarios lacked a matching fixture. On the lab host, the signed ZIP and MCPB both passed eight offline launch configurations and two invalid-flag checks. The lab then lost access to its management server, domain controller and SQL host before the service-restart test started. The signed local read runners verified the executable hash and stopped at native SDK connection preflight. Live results for this candidate are pending restoration of the lab.

The following runners accept the extracted signed executable and its expected SHA-256. Run the warehouse matrix on the lab host under each designated Windows identity. Use the local fixture and credential settings on the lab machines. Keep secret values, raw alert content and machine-specific profiles out of the repository.

| Evidence | Rerun |
| --- | --- |
| SDK source contracts | [Source read checks](../tests/Test-ScomLabSourceReads.ps1) |
| Reconciled operator contracts | [Operator read checks](../tests/Test-ScomLabOperatorReads.ps1) |
| Four host modes, warehouse grants and instrumentation | [Warehouse and catalogue checks](../tests/Test-ScomLabCandidate.ps1) |
| Disposable write and connection-recovery fixtures | [Signed-candidate fixture instructions](../tests/fixtures/README.md#run-against-the-signed-zip-candidate) |
