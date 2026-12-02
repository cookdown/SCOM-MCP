# Troubleshooting

## The assistant cannot find Cookdown SCOM MCP

Check the executable path in the client's MCP settings and keep its companion DLLs beside it. Restart the client and ask for the installed SCOM tools. `scom_get_help` can list them even when SCOM is unreachable. [Client setup](Getting-Started.md)

If a write tool is absent, confirm that the client launches with writes enabled. If SQL performance history is absent, check whether warehouse access is disabled. Restart the client before checking the catalogue again. [Host options](Getting-Started.md#choose-host-options)

## Help works, but the connection fails

Ask for `scom_test_connection`. Read `error` if present.

| Symptom | What to check |
| --- | --- |
| Missing or unreachable management server | Check the configured server name and network access from the Windows host. |
| Error naming `Microsoft.EnterpriseManagement` assemblies | Install the console SDK or set `SCOM_SDK_PATH` in the host environment to the complete `SDK Binaries` folder. |
| The SCOM connection was lost and could not be restored, with a stopped service or a timeout as SCOM's reason | SCOM was unreachable when the call tried to reconnect, for example while its Data Access service was stopped. Ask again once SCOM is back: the next call reconnects, and no restart is needed. `scom_test_connection` then reports `reconnects` and `lastReconnect`. |
| The SCOM connection was lost and could not be restored, with a logon or permission failure as SCOM's reason | The credential the error names no longer works, for example a changed password. Fix that entry before asking again: every call logs on again, and repeated failed logons can lock the account. |
| SCOM reported another identity after reconnecting | The credential now signs in as a different account from the one the server started with. Point it back at the first account, or restart the server to use the new one. |
| Missing Credential Manager entry | Save the domain account under the target named in the error, as the Windows user who runs the client. For integrated sign-in, rerun setup and select **Integrated**. [Credential sources](https://github.com/cookdown/SCOM-MCP/blob/main/docs/configuration.md#management-server-and-scom-credentials) |
| Only one of `SCOM_USERNAME` and `SCOM_PASSWORD` is set | The test harness needs both. For integrated or saved-account sign-in, remove both from the host environment. |

Restart the host through the client after correcting its settings. Check for `isConnected: true` and the expected `managementGroup` and `identity`.

## The group or account is wrong

Compare `managementServer` with the client's launch settings. For an unexpected `identity`, check environment credentials first, then the client's Windows user and that user's Credential Manager entry. [Setup and sign-in](Install-from-ZIP.md)

## A tool reports access denied

Ask your SCOM administrator to check the reported identity's role and scope for the alert or object. When reporting an issue, include the tool name and error with sensitive details removed. Use the repository’s Issues tab.

For `scom_get_performance_series` access errors, ask a DBA to check the effective SQL login and its warehouse permissions. Integrated SQL uses the Windows account that launched the host. After a denial, the host pauses SQL warehouse attempts for five minutes or until restart. [SQL warehouse permissions](https://github.com/cookdown/SCOM-MCP/blob/main/docs/configuration.md#data-warehouse-permissions)
