# Implementation Plan — 027 · Package script

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

Add one script and its docs. There is no change to `src/` beyond the version move.

- **`Directory.Build.props`:** gets `<Version>0.1.0</Version>`. Remove `<Version>` from `src/CookdownCommunity.Scom.Mcp.Host/CookdownCommunity.Scom.Mcp.Host.csproj`.
- **`.gitignore`:** add `/artifacts/`.
- **`tools/package/New-CookdownScomMcpPackage.ps1`** (new, ASCII, for 5.1 and 7):
  1. **Inputs:** `-SdkPath` (else `SCOM_SDK_PATH`), `-NoBuild`, `-BuildOutput` (default the Host's `bin\Release\net48`), `-OutputPath` (default `<repo>\artifacts`) and `-Force`. `SupportsShouldProcess` covers writing and replacing the zip.
  2. **Build:** unless `-NoBuild`, run `dotnet build <Host csproj> -c Release --no-incremental -p:ScomSdkPath=<path>`. A non-zero exit stops the script with the build's output. The Host's `AssertNoScomSdkInOutput` still runs as part of it.
  3. **Version:** read from `(Get-Item <exe>).VersionInfo.ProductVersion`, taking the part before `+`. It must match `^\d+\.\d+\.\d+$`.
  4. **SDK guard (FR-005):** list the files in the build output. Any `Microsoft.EnterpriseManagement*.dll` stops the script, naming each one, before anything is staged.
  5. **Trace the DLLs (FR-006):**
     - Read `obj/project.assets.json` beside the Host project, using the `net48/win-x64` target, else `net48`.
     - Map each package's `runtime` file names to the package.
     - Each `.dll` in the output must be one of Cookdown's own (`CookdownCommunity.Scom.Mcp.*.dll`) or a mapped package file; anything else stops the script, naming the DLL.

     This also catches stale DLLs left by an earlier build.
  6. **Stage** into a fresh `%TEMP%` folder, under `cookdown-scom-mcp-<version>\`:
     - the exe, `cookdown-scom-mcp.exe.config` and the traced DLLs;
     - `tools/setup/Install-CookdownScomMcp.ps1` and `tools/setup/README.md`;
     - the generated `THIRD-PARTY-NOTICES.txt`.
  7. **Notices:** for each package that contributes a DLL, list its ID, version, `<copyright>` and `<license>` or `<licenseUrl>`, from the `.nuspec` in the NuGet package folder that `project.assets.json` names. Then add:
     - each distinct license text, from `tools/package/licenses/<expression>.txt`, committed for `MIT` and `Apache-2.0`;
     - each package's `THIRD-PARTY-NOTICES.TXT`, deduplicated by content hash.

     An expression with no text, or a nuspec with no license, stops the script.
  8. **Zip:**
     - Write to `<OutputPath>\cookdown-scom-mcp-<version>.zip.partial` with `System.IO.Compression.ZipArchive`, using explicit `/`-separated entry names. Windows PowerShell 5.1's `Compress-Archive` can write `\` separators.
     - Reopen the zip and confirm two things: every entry is under `cookdown-scom-mcp-<version>/`, and none is `.pdb` or `Microsoft.EnterpriseManagement*`.
     - Rename it to the final name. An existing final zip is replaced only with `-Force`.
     - On any failure, delete the `.partial` file and the stage.
  9. **Print** the path, version, file count and SHA-256.
- **`tools/package/README.md`:** how to make a package, and the recipient's steps.
- **`tools/setup/README.md` and `user-wiki/Getting-Started.md`:** add the recipient's steps from the zip:
  1. `Unblock-File` the zip;
  2. extract it to a lasting folder, such as `%LOCALAPPDATA%\Programs\cookdown-scom-mcp-<version>`;
  3. run the setup script;
  4. run `-Remove` before deleting or replacing the folder.
- **`docs/027-package-script.md`:** the operator overview, with a link from `README.md`.

## Live proof

- **Fixture:** the [setup script fixture](../../tests/fixtures/README.md#setup-script), with story-owned names `cookdown-scom-mcp-story027`. Add a short `## Package script` section to `tests/fixtures/README.md` that points to it and names the 027 local record. No SCOM object is needed, so nothing is created or paced.
- **Checks:** under `specs/027-package-script/tests/`, each run by Claude Code 2.1.330 or later with `claude-sonnet-5-5` at medium effort, unattended.
  - **Shared helper:** `PackageCheck.ps1` dot-sources [026's `SetupScriptCheck.ps1`](../026-setup-script/tests/SetupScriptCheck.ps1) and then sets `$script:StoryName = 'cookdown-scom-mcp-story027'`. That reuses 026's tested pieces, which:
    - check that A and B differ;
    - check that the story names are absent;
    - check that no settings `env` supplies credentials;
    - make the registered-entry call through `tests/Invoke-McpTest.ps1`;
    - clean up.
  1. **`test-package-happy.ps1`:**
     - Run the package script with the local SDK copy.
     - Copy the zip to a scratch folder, add a `Zone.Identifier` stream (`ZoneId=3`), run `Unblock-File` and check that the stream is gone.
     - `Expand-Archive` to a fresh folder, then run the extracted `Install-CookdownScomMcp.ps1` unattended with `-Client Code` and the story names, and no `-ExePath`.
     - Confirm that the registered command is the extracted exe. Then make one `scom_test_connection` call through that entry.
     - **Pass:** `isConnected: true`, B's identity, no MCP error, and the zip entries as SC-001 lists.
     - Afterwards, `-Remove` and delete the scratch folders.
     - The result records the zip name, version, entry list, SHA-256, client, model, A and the identity.
  2. **`test-package-sdk-guard.ps1`:**
     - Copy the Release output to a scratch folder and add a copy of `cookdown-scom-mcp.exe.config` renamed `Microsoft.EnterpriseManagement.Core.dll`. No SDK binary is involved.
     - Run the package script with `-NoBuild -BuildOutput <scratch> -OutputPath <scratch out>`.
     - **Pass:** a non-zero exit, stdout or stderr naming `Microsoft.EnterpriseManagement.Core.dll`, and no `.zip` or `.partial` file in the output folder.
     - It makes no client call, because the failure is in the packaging tool, before any server exists. This mirrors 026's broken-SDK check; see complexity tracking.
- **Manual observation (SC-003):**
  1. copy the zip to the project owner's test machine;
  2. unblock it and extract it with Explorer;
  3. run setup interactively;
  4. call `scom_test_connection` from a client;
  5. record the machine, its SDK source (GAC or a copied folder), the client and the identity.
- **Known limits to record:**
  - **The build machine has the SDK in the GAC,** so the happy path doesn't show the host loading from `SCOM_SDK_PATH`. Only the manual observation can show that, and only if the test machine lacks the console.
  - **`Expand-Archive` never propagates a zip's `Zone.Identifier` to the files it extracts.** So the unblock step shows only that the zip was cleared. Explorer's behavior is covered by the manual observation.
- **Timebox:** one build session, about an hour. Lab use is one connection. A wrong-password run isn't needed: lab account B has eight recorded failed sign-ins, so avoid adding more.
