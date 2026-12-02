# 025 · Credential Manager connection

To connect with a separate SCOM account, run the following as the Windows user who runs the MCP client. `cmdkey` prompts for the password.

```powershell
cmdkey /generic:cookdown-scom-mcp /user:DOMAIN\user /pass
```

Restart the host and check `identity` in `scom_test_connection`. The host chooses credentials in this order.

1. **Test environment.** If either `SCOM_USERNAME` or `SCOM_PASSWORD` is set, both are required. The username must be in `DOMAIN\user` form.
2. **Credential Manager.** The host reads the generic credential named by `SCOM_CREDENTIAL_TARGET`, defaulting to `cookdown-scom-mcp`. An explicitly named target must exist in the client's Windows user's vault.
3. **Windows identity.** With both variables unset and no default credential, the host connects as its Windows account.

A failed sign-in returns an error. The host never retries with a different credential source on that attempt. A session without a vault can use integrated sign-in when no target is set.

[Rerun instructions](../specs/025-credential-manager-connection/proof.md)

[Specification](../specs/025-credential-manager-connection/spec.md)
