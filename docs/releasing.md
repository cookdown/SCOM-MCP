# Releases

## Getting the V1 packages

Ask your administrator for the signed 1.0.0 package and its matching checksum file. Maintainers can retrieve both from the [signed build](#download-a-signed-build).

| File                     | What it is                                               |
| ------------------------ | -------------------------------------------------------- |
| `cookdown-scom-mcp.mcpb` | The MCP bundle — what Claude Desktop installs            |
| `cookdown-scom-mcp.zip`  | The same server as a plain folder, for other MCP clients |
| `SHA256SUMS.txt`         | Checksums for both                                       |

Release binaries are Authenticode signed by **Squared Up Ltd**. Cookdown authors and maintains
this server; Squared Up Ltd holds the copyright and publishes it, so Squared Up Ltd is the
publisher name Windows shows. See [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

## Verifying a download

This server runs on or beside a management server, so verify before you install. Check the file
against the release's `SHA256SUMS.txt`:

```powershell
Get-FileHash .\cookdown-scom-mcp.mcpb -Algorithm SHA256
```

Then confirm the signature on the extracted executable:

```powershell
Get-AuthenticodeSignature .\cookdown-scom-mcp.exe | Format-List Status, SignerCertificate
```

`Status` must be `Valid` and the signer must be Squared Up Ltd. Anything else — including
`NotSigned` — means you are not holding an official build.

Only maintainers can produce a signed build. Anyone may build the source, and those binaries are
unsigned; that is expected, and is the difference between a build of this project and a release
of it.

## Building artifacts yourself

On a Windows machine with the SCOM operations console installed:

```powershell
./packaging/build-bundle.ps1 -Version 1.0.0
```

This produces the same three files under `artifacts/`, unsigned.

The build compiles against Microsoft's SCOM SDK assemblies, which are **not** redistributable
and are therefore neither committed here nor included in any artifact — the server loads them at
runtime from the SCOM installation on the machine. `build-bundle.ps1` fails if a Microsoft SCOM
assembly ever reaches the output. Do not relax that check. See
[SCOM SDK assemblies](scom-sdk.md) and [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

## Download a signed build

The **Build signed packages** workflow builds, signs and verifies the ZIP and MCPB. After merging the reviewed V1 changes, push the tag `v1.0.0` on the merged commit. The protected `release` environment accepts `v*` tags. For a lab candidate use a tag such as `v1.0.0-candidate.1`. To rerun a build manually, select the reviewed tag as the workflow ref and enter the version without its leading `v`. The workflow produces downloadable files without creating a GitHub Release or publishing to the MCP Registry. [Workflow runs](https://github.com/cookdown/SCOM-MCP/actions/workflows/release.yml)

### While the source repository is private

Open a successful run and download **release-artifacts** from its summary, or use the command below with the run ID. Candidate and manual builds also retain the matching Adapter PDB in **lab-recovery-symbols** for 14 days. The run shows when each artifact expires.

```shell
gh run download RUN_ID --repo cookdown/SCOM-MCP --name release-artifacts --dir build-1.0.0
```

### Before making the source repository public

GitHub allows any signed-in user to download Actions artifacts from a public repository. In that case this workflow still builds, signs and verifies the packages, then skips artifact uploads. [GitHub artifact permissions](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)

Before changing visibility, copy any existing Release assets and retained Actions artifacts that need to stay private, verify the copies and remove those downloads from GitHub. Include candidate symbols. Finish outstanding runs first and use tags containing the new workflow for future builds. Rerunning an older tag can execute its original publication steps.
