# 026 · Setup script

Run `.\tools\setup\Install-CookdownScomMcp.ps1` as the Windows user who runs your MCP client. Setup offers integrated sign-in (default) or a saved SCOM account, locates the SDK, registers the detected Claude clients and checks the connection. [Setup instructions and removal](../tools/setup/README.md)

The client entry points to the local executable and configures the management server, SDK location and, when needed, the credential target. If the connection check fails, correct the settings and rerun setup or use `-Remove`. Registration and credential changes precede the check.

[Rerun instructions](../specs/026-setup-script/proof.md)

The retained checks exercise unattended setup. Interactive prompts, folder selection and launching Claude Desktop require separate verification.

The [combined package regression](027-package-script.md#combined-release-package-checks) verifies both launch flags and configuration restoration in isolated client files.

[Specification](../specs/026-setup-script/spec.md)
