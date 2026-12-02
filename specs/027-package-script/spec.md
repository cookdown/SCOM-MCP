# Feature Specification — 027 · Package script

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Source**: the project owner, 23 November 2026. During story 026's manual observation, he asked how to share the server with other machines. Rather than zipping the whole `bin` folder, the agreed route is a script that builds one shareable zip.

## Goal

A maintainer runs one script that builds the server and writes a versioned zip. The zip can be shared and installed by extracting it and running the setup script inside it. The story passes when:

- a fresh extraction of the zip, set up with the bundled setup script, lets Claude Code call `scom_test_connection` and get `isConnected: true` with the saved account's identity;
- the zip holds no SCOM SDK assembly and no debug symbols;
- a build output that contains a SCOM SDK assembly produces no zip.

## Dependencies and assumptions

- **Setup script.** The package uses the [setup script](../../tools/setup/README.md):
  - `Install-CookdownScomMcp.ps1` looks for `cookdown-scom-mcp.exe` in its own folder before the repository's Release build. Placed beside the exe, it needs no `-ExePath`.
  - The host's SDK search includes the exe folder, after `SCOM_SDK_PATH` and before the install folders. [ScomSdkResolver.cs](../../src/CookdownCommunity.Scom.Mcp.Host/Sdk/ScomSdkResolver.cs)
  - The setup script refuses a `Zone.Identifier` stream on the SDK assemblies when run unattended. It also refuses the stream on itself and on the exe only when it is run blocked; the README tells recipients to `Unblock-File` the download first.
- **The SDK must not ship.** The Adapter references the SDK with `Private=false`. The Host's `AssertNoScomSdkInOutput` target fails a build whose output holds `Microsoft.EnterpriseManagement*.dll`. The package script adds its own check of the staged files, because it can be pointed at output that didn't come from that build. [Host project](../../src/CookdownCommunity.Scom.Mcp.Host/CookdownCommunity.Scom.Mcp.Host.csproj)
- **Versioning.** `Directory.Build.props` sets the shared product version for the Host, Adapter and Core. The package uses that version for the archive name.

## Domain handoff

- **Expert's starting reference.** This story makes no SCOM SDK call. The references are:
  - `dotnet build -c Release` with the SDK reference path from `SCOM_SDK_PATH`, as in [the build steps](../../docs/001-scom-connection-test.md);
  - `Compress-Archive` or `System.IO.Compression.ZipFile` for the zip;
  - each NuGet package's `.nuspec` license metadata, found through the restore's `obj/project.assets.json`, for the notices.
- **Fixture.** The [setup script fixture](../../tests/fixtures/README.md#setup-script): lab account B, the copied `SDK Binaries` folder, and story-owned entry and target names (`cookdown-scom-mcp-story027`). No SCOM object is needed.
- **Expected result.**
  - The package script exits 0 and writes `cookdown-scom-mcp-<version>.zip`.
  - The zip's contents, all inside one top-level folder `cookdown-scom-mcp-<version>\`:
    - the exe, its `.config` and the Release DLLs, without any `Microsoft.EnterpriseManagement*.dll`;
    - no `.pdb` files;
    - `Install-CookdownScomMcp.ps1` and its `README.md`, beside the exe;
    - `THIRD-PARTY-NOTICES.txt`.
  - The version in the zip name matches the built exe's product version.
  - After a fresh extraction and setup, `scom_test_connection` returns `{ "isConnected": true, "managementServer": "<lab server>", "managementGroup": "<group>", "identity": "<B as SCOM reports it>" }`.
- **Likely mistake.** A maintainer might zip `bin\Release` by hand, which ships `.pdb` files and leaves out the setup script and the notices. Or they might copy the SCOM SDK into the package so it "just works". The intended behavior is the package script. Each machine supplies its own SDK, from the GAC or from a copied `SDK Binaries` folder.

## User Scenarios & Testing

Retain two short checks, run unattended on the build machine. Each check:

- removes `SCOM_USERNAME` and `SCOM_PASSWORD` from its own environment and from every process it starts;
- uses story-owned names;
- records the client version, the exact model, the Windows account and the identity SCOM reported.

[Proof convention](../../.specify/memory/constitution.md#vi-minimal-tests)

1. **Happy path: package, extract, set up, call.**
   - **Given:** a clean build.
   - **When:** the package script runs. Then the zip is copied with a `Zone.Identifier` stream to simulate a download, unblocked with `Unblock-File` and extracted to a fresh folder. Finally the extracted `Install-CookdownScomMcp.ps1` runs unattended with `-ManagementServer`, `-Credential`, `-SdkPath`, `-Client Code`, `-Name` and `-CredentialTarget`, and no `-ExePath`.
   - **Then:** Claude Code calls `scom_test_connection` on the registered entry and gets `isConnected: true` with B's identity as SCOM reports it.
   - **Also:**
     - the registered command is the extracted exe;
     - the zip's entries match the expected result;
     - the zip name's version equals the exe's product version.
   - **Afterwards:** `-Remove` with the same names deletes the entry and the registration, and the fresh folder is deleted.
2. **Named failure: an SDK assembly in the output.**
   - **Given:** a staged build output with a file named `Microsoft.EnterpriseManagement.Core.dll` added. Any DLL renamed will do; no SDK binary is copied.
   - **When:** the package script runs on it.
   - **Then:** it exits non-zero with an error naming that file, and no zip is written or left at the output path.

**Manual observation, not retained.** the project owner, 2026-11-23: once, on the project owner's test machine:

1. copy the zip;
2. unblock it;
3. extract it to a lasting folder;
4. run the setup script interactively;
5. call `scom_test_connection` from a client;
6. record the machine, how it supplies the SDK, the client and the identity in the proof.

## Functional Requirements

- **FR-001 One script.** Add `tools/package/New-CookdownScomMcpPackage.ps1`. It:
  - runs on Windows PowerShell 5.1 and PowerShell 7 and needs no elevation;
  - stops before writing anything when an input check fails.
- **FR-002 Build.**
  - It builds the Host in Release, unless `-NoBuild` is given. The SDK reference path comes from `SCOM_SDK_PATH` or `-SdkPath`, and a missing path stops with the build's own message.
  - `-NoBuild` packages an existing output folder, named by `-BuildOutput`, which defaults to `src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48`.
- **FR-003 Version.**
  - `Directory.Build.props` sets one `<Version>`, starting at `0.1.0`, so the exe, the DLLs and the zip carry it.
  - The script reads the version back from the staged exe's product version, not from the props file, taking the part before any `+<commit>` suffix. The zip is named `cookdown-scom-mcp-<version>.zip`.
  - The Host project's own `<Version>` is removed, so the version is defined in one place.
- **FR-004 Contents.** The script stages into a fresh temporary folder. Every zip entry sits under one top-level folder, `cookdown-scom-mcp-<version>\`, so extracting gives one folder and two versions can sit side by side. The folder holds:
  - the exe, `cookdown-scom-mcp.exe.config` and every `.dll` in the output, with no subfolders and no other files;
  - `tools/setup/Install-CookdownScomMcp.ps1` and `tools/setup/README.md`, in the same folder as the exe;
  - `THIRD-PARTY-NOTICES.txt`.

  `.pdb`, `appsettings.json` and any other files are left out.
- **FR-005 No SCOM SDK.**
  - Before writing the zip, the script checks the staged files. If any is named `Microsoft.EnterpriseManagement*.dll`, it stops, naming each one.
  - It then confirms that the zip it wrote holds none.
- **FR-006 Notices.**
  - `THIRD-PARTY-NOTICES.txt` lists each NuGet package with an assembly in the stage, using the package's `.nuspec`: its ID, its version, its copyright, and its license expression or license URL.
  - It then gives the full text of each license expression used, once each. The texts are committed under `tools/package/licenses/`, and an expression with no committed text stops the script.
  - It also includes each distinct `THIRD-PARTY-NOTICES.TXT` that a package ships, once each.
  - A staged DLL that is neither Cookdown's own nor traced to a package stops the script, naming the DLL.
  - Cookdown's own license is not included yet.
- **FR-007 Output.**
  - The zip is written to `-OutputPath`, default `artifacts/` at the repository root, which is git-ignored.
  - An existing zip of the same name is replaced only with `-Force`.
  - A failed run leaves no partial zip.
  - The script prints the zip's path, its version, its file count and its SHA-256.
- **FR-008 Docs.**
  - `tools/package/README.md` covers making a package.
  - The setup README and `user-wiki/Getting-Started.md` gain the recipient's steps: unblock the zip, extract it to a lasting folder, run the setup script, and use `-Remove` before deleting the folder.

## Success Criteria

- **SC-001**: Path 1's local result shows all of these:
  - the zip name, version, file list (every entry under `cookdown-scom-mcp-<version>/`) and SHA-256;
  - no `.pdb` and no `Microsoft.EnterpriseManagement*` entry;
  - the registered command inside the fresh extraction folder;
  - one `scom_test_connection` call returning `isConnected: true` with B's identity, with no MCP error;
  - nothing left after `-Remove`.
- **SC-002**: Path 2's local result shows a non-zero exit, an error naming `Microsoft.EnterpriseManagement.Core.dll`, and no zip at the output path.
- **SC-003**: The proof records the project owner's manual installation on the test machine, or marks it unverified.

## Stop condition

Declare the verdict when both retained checks have a passing result, or when the first blocker appears. One blocker would be a build that can't run without the SDK copy and doesn't produce one. Another would be a NuGet package whose license metadata can't be read. Timebox: one build session, about an hour, plus no lab time beyond the happy path's single connection.

## Out of scope

- Code signing of the scripts or binaries. Recipients unblock the zip and use the setup README's execution-policy steps.
- Publishing a GitHub release, CI packaging or an installer (MSI or MSIX).
- Cookdown's own license file.
- Updating an existing installation in place. A recipient runs `-Remove`, replaces the folder and runs setup again.
- Packaging any SCOM SDK assembly.

## Decisions

The project owner, 2026-11-23:

- **Version:** a `<Version>` in `Directory.Build.props`, read back from the built exe. The first version is `0.1.0` (clarify).
- **Zip layout:** one versioned top-level folder, `cookdown-scom-mcp-<version>\`, rather than files at the zip root (clarify).
- **Proof location:** retained checks on the build machine, from a fresh extraction, plus one manual installation on the project owner's test machine.
- **Signing:** out of scope.
- **License:** third-party notices only, for now.
