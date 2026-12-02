# Configuration reference

## Host options

The host reads its capability switches when the process starts. Restart your MCP client after
changing its configuration so it discovers the new tool list.

Clients can cache the tool catalogue privately for 30 minutes. The default mode reports the package version. Other modes add `+sdk-only`, `+writes` or `+writes.sdk-only` to the MCP version so a client can distinguish their catalogues. If your client persists tools by registration name alone, refresh its tool list when you change modes.

| Launch arguments | SDK reads and recent performance | SQL warehouse history | Alert updates and action execution |
| --- | --- | --- | --- |
| None | Available | Available on request | Hidden |
| `--disable-data-warehouse` | Available | Hidden | Hidden |
| `--enable-writes` | Available | Available on request | Available under the SCOM account's permissions |
| Both switches | Available | Hidden | Available under the SCOM account's permissions |

ZIP clients can put the switches in their `args` array. The ZIP setup script accepts
`-DisableDataWarehouse` and `-EnableWrites` and registers the corresponding launch arguments.
The MCPB extension offers **Disable SQL warehouse history** and **Enable SCOM write operations**.
It passes the choices as `--disable-data-warehouse=true` or `false` and `--enable-writes=true`
or `false`. Either form of the warehouse opt-out takes precedence over a SQL connection override.
`SCOM_DISABLE_DATA_WAREHOUSE=true` also disables warehouse access for standalone clients. A
`false` checkbox value preserves any existing warehouse opt-out. Write permission comes from
process arguments and SCOM roles. Tool arguments cannot change host capabilities.

## Management server and SCOM credentials

Set the management server in one of these places, in order of precedence.

1. Launch argument `--Scom:ManagementServer=<name>`.
2. Environment variable `SCOM_Scom__ManagementServer`.
3. Environment variable `SCOM_SERVER`.
4. `Scom:ManagementServer` in `appsettings.json` beside the executable.

The standalone host requires a management server setting for SDK calls. The MCPB configuration
prefills `localhost` for installations on a management server. When setting up a workstation,
replace it with your management server's name.

The host uses the first configured SCOM credential source in this order.

1. `SCOM_USERNAME` and `SCOM_PASSWORD` for test harnesses. Set both and use `DOMAIN\user`.
   A partial pair returns an error before any connection attempt.
2. A generic Windows Credential Manager entry named by `SCOM_CREDENTIAL_TARGET` or the default
   target `cookdown-scom-mcp`. Store a `DOMAIN\user` account through the ZIP setup script.
   An explicitly named target must exist in the launching Windows user's vault.
3. The launching Windows account when there is no saved default entry or explicit target.

Use `scom_test_connection` to check the management group and identity. SQL warehouse permissions
are checked independently. Integrated SQL uses the Windows identity running the host, including
when the SDK uses a different saved SCOM credential.

## Warehouse and SDK settings

| Environment variable        | Default        | What it does                                            |
| --------------------------- | -------------- | ------------------------------------------------------- |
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

When the first warehouse request needs it, the server finds the database by reading the
`Microsoft.SystemCenter.DataWarehouse` instance. That needs only ordinary read permission.

The obvious alternative, `Administration.Settings.GetDefaultValue`, requires SCOM administrator
rights, and so would fail for exactly the read-only operator this server expects to run as.

Set `SCOM_DW_CONNECTION_STRING` explicitly only if discovery cannot work in your environment —
for example where the warehouse is reached through an alias that the registered instance does
not know about. Startup, discovery and SDK calls have no warehouse dependency. Disabling the
warehouse removes the SQL tool and prevents discovery, connection opens and SQL commands.

## Data warehouse permissions

Warehouse performance history requires **SQL Server** read permission. Ask the DBA to verify
the effective SQL login and its membership in `OpsMgrReader` on the warehouse database, usually
`OperationsManagerDW`. For integrated SQL the login is the launching Windows account.
For example, a DBA can provision a read account with these commands.

```sql
CREATE USER [DOMAIN\username] FOR LOGIN [DOMAIN\username];
ALTER ROLE [OpsMgrReader] ADD MEMBER [DOMAIN\username];
```

After an access denial the host pauses warehouse attempts for five minutes. A restart clears
that pause. SDK reads and recent operational performance remain available under the SCOM account.

## SCOM SDK path

Usually unnecessary — see [SCOM SDK assemblies](scom-sdk.md) for how the server finds them and
when you need to point it at a copy yourself.
