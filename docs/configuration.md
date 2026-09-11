# Configuration reference

Every setting is optional and all are environment variables, because that is how an MCP client
configures a server it launches. In Claude Desktop they are the fields on the extension's
configuration screen; in other clients they go in the `env` block of your MCP configuration.

| Environment variable        | Default        | What it does                                            |
| --------------------------- | -------------- | ------------------------------------------------------- |
| `SCOM_SERVER`               | `localhost`    | The management server to connect to.                    |
| `SCOM_CHECK_INTERVAL`       | `00:00:15`     | How often to re-verify the connection's health.         |
| `SCOM_DW_CONNECTION_STRING` | _(discovered)_ | Overrides data warehouse discovery.                     |
| `SCOM_DW_TIMEOUT`           | `00:01:00`     | Timeout for data warehouse queries.                     |
| `SCOM_RAW_RETENTION`        | `10.00:00:00`  | How long this deployment keeps raw performance samples. |
| `SCOM_HOURLY_RETENTION`     | `400.00:00:00` | How long it keeps hourly aggregates.                    |
| `SCOM_SDK_PATH`             | _(discovered)_ | Folder holding the SCOM SDK assemblies.                 |

Durations are .NET `TimeSpan` strings: `d.hh:mm:ss`, so `10.00:00:00` is ten days.

## Retention settings

These should match your own grooming settings, which you will find in the console under
**Administration → Data Warehouse**. The defaults are SCOM's defaults.

`scom_get_performance_series` uses them to choose an aggregation level for a request. If your
management group grooms raw samples at two days but the server still believes the default ten,
a five-day request resolves to raw data and quietly returns a series that starts two days ago
instead of five.

## Data warehouse discovery

By default the server finds the warehouse through the management group, by reading the
`Microsoft.SystemCenter.DataWarehouse` instance. That needs only ordinary read permission.

The obvious alternative, `Administration.Settings.GetDefaultValue`, requires SCOM administrator
rights, and so would fail for exactly the read-only operator this server expects to run as.

Set `SCOM_DW_CONNECTION_STRING` explicitly only if discovery cannot work in your environment —
for example where the warehouse is reached through an alias that the registered instance does
not know about.

## Data warehouse permissions

Reading performance history is a **SQL Server** permission, and SCOM operator rights do not
grant it. If alert queries work and performance queries fail, this is almost always why. Ask a
DBA to run, against the data warehouse database (usually `OperationsManagerDW`):

```sql
CREATE USER [DOMAIN\username] FOR LOGIN [DOMAIN\username];
EXEC sp_addrolemember 'OpsMgrReader', 'DOMAIN\username';
```

The server detects this specific case and explains it, rather than surfacing a raw SQL error.

## SCOM SDK path

Usually unnecessary — see [SCOM SDK assemblies](scom-sdk.md) for how the server finds them and
when you need to point it at a copy yourself.
