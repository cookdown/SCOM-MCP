# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `scom_query_alerts` — query live alerts from the SCOM SDK by severity, resolution state,
  name, entity and time raised.
- `scom_get_performance_series` — read performance counter history from the SCOM data
  warehouse, auto-selecting raw, hourly or daily aggregates for the requested window.
- Data warehouse discovery through the management group, requiring only read permission.
- Allow-listed, escaped SCOM criteria construction and fully parameterised warehouse SQL.
- MCPB bundle and zip packaging, with publication to the official MCP Registry.
- `ScomSdkResolver`, which loads Microsoft's SCOM SDK assemblies from the machine's own SCOM
  install at runtime, tolerating a generation mismatch with the one we compiled against.
- `Scom:RawDataRetention` and `Scom:HourlyDataRetention` settings, so the automatic
  raw/hourly/daily choice reflects this deployment's actual grooming rather than SCOM's
  defaults.

### Changed

- **Microsoft's SCOM SDK assemblies are no longer included in any release artifact.** They are
  Microsoft's and not redistributable, so the server resolves them from the machine's own SCOM
  installation instead, and the packaging script fails the build if one reaches the output. A
  machine running the server now needs the SCOM operations console installed, or a copy of
  `SDK Binaries` that `SCOM_SDK_PATH` points at.
- `scom_get_performance_series` returns up to 1000 samples by default (5000 maximum), rather
  than 50 — a single day of one counter is already around 288 samples.
- A truncated performance result now keeps the most recent samples from every matching series
  instead of filling the whole budget from the alphabetically first entity.
- `summaryValueType` is omitted from a performance result when the resolution resolved to raw,
  where no aggregate was read.

### Fixed

- The SCOM connection no longer caches a first-attempt failure for the lifetime of the process,
  so a management server that was briefly unreachable no longer requires a client restart.
- `nameContains` matches `%` and `_` literally instead of treating them as SQL wildcards.
- Lookback hours are clamped, so a very large value no longer fails deep inside ADO.NET.
- A sub-second `DataWarehouseQueryTimeout` no longer truncates to zero, which SQL Server reads
  as no timeout at all.
- Performance rows with a null entity display name no longer fail the whole query.
- `SHA256SUMS.txt` no longer lists a stale hash of itself, which made `sha256sum -c` report a
  failure on every release.
- A `workflow_dispatch` release is now tagged `v<version>` rather than published against
  `main`, which left the MCP registry pointing at a download URL that did not exist.

[Unreleased]: https://github.com/cookdown/SCOM-MCP/commits/main
