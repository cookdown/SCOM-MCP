# Package script

`New-CookdownScomMcpPackage.ps1` builds the server and writes one zip to share, `artifacts\cookdown-scom-mcp-<version>.zip`. Every entry sits under `cookdown-scom-mcp-<version>\`:

| File | What it is |
| --- | --- |
| `cookdown-scom-mcp.exe`, `.exe.config` and the DLLs | The server and the NuGet assemblies it needs |
| `Install-CookdownScomMcp.ps1`, `README.md` | The [setup script](../setup/README.md), beside the exe so it finds it |
| `THIRD-PARTY-NOTICES.txt` | Each NuGet package's version, copyright and license, then the license texts and the packages' own notices |

The zip leaves out debug symbols and Microsoft's SCOM SDK. The SDK isn't redistributable: the build compiles against it, and each machine supplies its own.

## Make a package

On a machine with the .NET SDK, from the repository:

```powershell
.\tools\package\New-CookdownScomMcpPackage.ps1 -SdkPath 'C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries'
```

`-SdkPath` defaults to `SCOM_SDK_PATH`. The script builds in Release into a fresh folder and prints the zip's path, version, file count and SHA-256.

- **Version.** It comes from `<Version>` in `Directory.Build.props`, read back from the built exe. Bump it there before sharing a new package.
- **Existing zip.** One of the same name is replaced only with `-Force`.
- **`-WhatIf`.** Builds and checks everything, but writes no zip.
- **`-NoBuild`.** Packages an existing output folder: the Host's `bin\Release\net48`, or `-BuildOutput <folder>`.

The script stops before writing the ZIP if the build output contains any of the following.

- a `Microsoft.EnterpriseManagement*.dll`;
- a subfolder;
- a DLL it can't trace, through `obj\project.assets.json`, to Cookdown or to a NuGet package;
- a package whose license has no text under `licenses\`. Add `licenses\<SPDX id>.txt` for a new license and run it again.

## Share and install

Give recipients the ZIP and its SHA-256 hash. The archive is unsigned. Its README explains how to unblock and extract it, run setup and check the connection. [Install from the ZIP](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Install-from-ZIP)
