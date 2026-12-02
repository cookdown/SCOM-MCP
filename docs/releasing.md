# Releases

## What a release contains

| File                     | What it is                                               |
| ------------------------ | -------------------------------------------------------- |
| `cookdown-scom-mcp.mcpb` | The MCP bundle — what Claude Desktop installs            |
| `cookdown-scom-mcp.zip`  | The same server as a plain folder, for other MCP clients |
| `SHA256SUMS.txt`         | Checksums for both                                       |

Release binaries are Authenticode signed by **Squared Up Ltd**. Cookdown authors and maintains
this server; Squared Up Ltd holds the copyright and publishes it, so Squared Up Ltd is the
publisher name Windows shows. See [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

Versions follow [semantic versioning](https://semver.org/spec/v2.0.0.html). A version with a
hyphen, such as `0.1.0-rc1`, is a prerelease and is marked as one, so it never becomes the
"latest release" that the README points downloads at.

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
./packaging/build-bundle.ps1 -Version 0.1.0
```

This produces the same three files under `artifacts/`, unsigned.

The build compiles against Microsoft's SCOM SDK assemblies, which are **not** redistributable
and are therefore neither committed here nor included in any artifact — the server loads them at
runtime from the SCOM installation on the machine. `build-bundle.ps1` fails if a Microsoft SCOM
assembly ever reaches the output. Do not relax that check. See
[SCOM SDK assemblies](scom-sdk.md) and [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

## The MCP registry

Released versions are listed in the [official MCP registry](https://registry.modelcontextprotocol.io)
as `com.cookdown/scom-mcp`. The registry hosts no code: the entry points at the GitHub release
asset above, pinned by its SHA-256 digest, so what the registry serves and what this repository
released are the same bytes by construction.

## For maintainers

### Private lab candidates

The protected signing environment accepts version tags. Tag the reviewed feature-branch
commit using the reserved form `v<version>-candidate.<iteration>`, for example
`v0.2.0-candidate.1`. First confirm that the workflow at that commit has the
candidate condition on both publication jobs. Use a new tag for each distinct commit.

The candidate build requires signing and uploads the ZIP, MCPB and checksums as
the Actions artifact `release-artifacts`. Access follows the repository's visibility.
GitHub Release and registry jobs skip
candidate versions. The build extracts both packages, checks the publisher and timestamp,
compares executable hashes and tests the installed tool catalogue in every host mode.
The separate `lab-recovery-symbols` artifact holds the matching Adapter PDB for the
disposable-connection test. Download it from the same run when running that check.
Download the specific run's artifact to the lab with `gh run download <run-id> --repo cookdown/SCOM-MCP --name release-artifacts --dir <local-directory>`. Record the commit,
run ID and hashes with the acceptance results. Public packages and the wiki have their own
release decision.

Publishing a release requires credentials held by the maintainers. The process is documented
separately and is not needed to build, test, or contribute to this project.
