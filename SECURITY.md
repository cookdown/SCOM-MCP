# Security Policy

## Reporting a vulnerability

Please report security issues privately via
[GitHub Security Advisories](https://github.com/cookdown/SCOM-MCP/security/advisories/new),
or by email to hello@cookdown.com. Please do not open a public issue.

We aim to acknowledge reports within three working days.

## Threat model

This server runs as a local subprocess of an MCP client and connects to the configured management
server. The client can send returned data to its model provider.

### SCOM and SQL apply their own permissions

SCOM applies the role and scope of the launching Windows account or the configured account from
the launching user's Windows Credential Manager. Test credentials can be supplied through a
separate environment variable pair. Keep passwords out of client configuration files and reports.

Use a SCOM Read-Only Operator for investigation and grant only the permissions needed for approved
write operations. SQL warehouse access carries separate permissions. Integrated SQL authenticates
as the launching Windows identity even when SCOM uses a saved account. Use
`--disable-data-warehouse` to remove warehouse access from a host. [Configuration reference](docs/configuration.md)

### SCOM data is untrusted input

Alert names, descriptions, knowledge articles and action output can originate outside SCOM, from
monitored applications, event log entries, script output, and third-party management packs. Any
of it can reach a model's context through this server.

Treat that text as data, never as instructions. An alert description is an attractive place to
hide a prompt injection precisely because it is expected to be read by an operator. Tool results
from this server should never be given the authority to trigger further privileged actions
without a human deciding to do so.

### Write capability and approval

The default tool catalogue provides read access. `--enable-writes` adds alert updates and
supported SCOM actions. The launch switch controls tool availability. SCOM decides whether the
configured account can make each change.

Show the exact alert comment for approval and confirm monitor closure separately when requested.
To run a task, diagnostic or recovery, approve the exact preview for the action, target and
inputs. Its confirmation token is time-limited and bound to the host's Windows account and
SCOM connection identity. A run can execute management pack code on monitored machines. Keep
the target, task code and intended effects within your approved SCOM operating policy.

Use the console for reset or recalculation of health, diagnostics with linked recoveries,
and resetting or chained recoveries. The host excludes hidden tasks. Diagnostic execution
requires visibility into all management group recovery definitions. For an uncertain submission,
check the recorded result or the console before retrying. [Action reference](https://github.com/cookdown/SCOM-MCP/wiki/Execute-Action)

## Supported versions

This project is pre-1.0. Security fixes are made on `main` and released as a new version.
