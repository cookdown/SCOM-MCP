# Security Policy

## Reporting a vulnerability

Please report security issues privately via
[GitHub Security Advisories](https://github.com/cookdown/SCOM-MCP/security/advisories/new),
or by email to hello@cookdown.com. Please do not open a public issue.

We aim to acknowledge reports within three working days.

## Threat model

This server runs as a local subprocess of an MCP client, on or beside a SCOM management
server. Three properties are worth understanding before deploying it.

### It holds no credentials, and makes no access decisions

The server connects to SCOM as the Windows user that launched it, and SCOM applies that
user's role scoping server-side. There is no credential store, no service account, and no
authorization logic of our own to get wrong. A user sees exactly what the operations console
would show them.

The practical consequence: **the server is exactly as privileged as the account running it.**
Run it as a SCOM Read-Only Operator unless a specific tool needs more. Do not run it as a SCOM
administrator out of convenience — that grants a language model administrative reach over your
monitoring estate.

### SCOM data is untrusted input

Alert names, descriptions, and knowledge articles are text that originates outside SCOM — from
monitored applications, event log entries, script output, and third-party management packs. Any
of it can reach a model's context through this server.

Treat that text as data, never as instructions. An alert description is an attractive place to
hide a prompt injection precisely because it is expected to be read by an operator. Tool results
from this server should never be given the authority to trigger further privileged actions
without a human deciding to do so.

### Writes are not implemented yet, and will be gated when they are

The current tools are strictly read-only and annotated as such. Planned write operations —
updating alerts, setting maintenance mode, and running SCOM tasks — carry meaningfully
different risk. In particular, **running a SCOM task is arbitrary remote code execution on
monitored machines by design.** When implemented it will ship disabled, require explicit
opt-in, and be restricted to an allow-list of task IDs.

## Supported versions

This project is pre-1.0. Security fixes are made on `main` and released as a new version.
