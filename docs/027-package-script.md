# 027 · Package script

From the repository root, build a versioned ZIP for distribution.

```powershell
.\tools\package\New-CookdownScomMcpPackage.ps1 -SdkPath 'C:\SCOM\SDK Binaries'
```

The script prints the archive path, version and SHA-256. Share the ZIP and hash together. The ZIP contains the host, its dependencies, setup script, README and third-party notices. Each recipient supplies the Microsoft SCOM SDK. [Packaging options and checks](../tools/package/README.md) · [Install the ZIP](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Install-from-ZIP)

[Rerun instructions](../specs/027-package-script/proof.md)

The retained installation check uses a fresh extraction on the build machine. Installation on a separate recipient machine remains unverified.

## Combined release package checks

`packaging/build-bundle.ps1` produces a flat `cookdown-scom-mcp.zip`, an MCPB with the payload under `server/`, and `SHA256SUMS.txt`. The donor story's versioned directory assertion applies to the standalone packaging command above. The combined regression exercises the release layouts and the SDK leak guard in both payload staging and the release packer.

Run the following with the candidate ZIP and MCPB. Set `SCOM_SDK_PATH` to the SDK directory on the test machine.

```powershell
npm install --ignore-scripts --prefix tests/.out/mcpb-test @anthropic-ai/mcpb@2.1.2
./tests/Test-ReleaseClientRegistration.ps1 `
  -Zip <candidate-zip> -Mcpb <candidate-mcpb> `
  -McpbResolverModule tests/.out/mcpb-test/node_modules/@anthropic-ai/mcpb/dist/shared/config.js
```

The test extracts both archives, compares their executable hashes and starts the server from each generated launch configuration. The ZIP setup runs against temporary Code and Desktop configuration files and a vault substitute under a unique target. It exercises all four flag combinations, failed Code registration and restoration, Desktop backup restoration, and the missing Runtime guard. The MCPB test calls the published resolver to verify that the defaults and each checkbox selection yield literal boolean arguments and the intended tool catalogue. [MCPB resolver source](https://github.com/modelcontextprotocol/mcpb/blob/v2.1.2/src/shared/config.ts)

Native Claude Desktop installation and real Credential Manager sign-in require a separate acceptance run. Restart Claude Desktop after saving checkbox values so a new host process receives them. [Claude Desktop restart report](https://github.com/modelcontextprotocol/mcpb/issues/304)

[Specification](../specs/027-package-script/spec.md)
