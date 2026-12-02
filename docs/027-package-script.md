# 027 · Package script

From the repository root, build a versioned ZIP for distribution.

```powershell
.\tools\package\New-CookdownScomMcpPackage.ps1 -SdkPath 'C:\SCOM\SDK Binaries'
```

The script prints the archive path, version and SHA-256. Share the ZIP and hash together. The ZIP contains the host, its dependencies, setup script, README and third-party notices. Each recipient supplies the Microsoft SCOM SDK. [Packaging options and checks](../tools/package/README.md) · [Install the ZIP](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Install-from-ZIP)

[Rerun instructions](../specs/027-package-script/proof.md)

The retained installation check uses a fresh extraction on the build machine. Installation on a separate recipient machine remains unverified.

[Specification](../specs/027-package-script/spec.md)
