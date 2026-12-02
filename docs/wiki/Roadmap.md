# Roadmap

Today, Cookdown runs as a local Windows host. Operators can investigate alerts, health, maintenance and performance, update an alert, and preview and confirm supported SCOM actions. [Current tools](Tools.md) · [ZIP installation](Install-from-ZIP.md)

## Under consideration

| Area | Proposed workflow | Still to decide |
| --- | --- | --- |
| Management pack authoring | Draft and validate rules, monitors, discoveries or overrides. Show the affected targets and pack dependencies. | First workflow and whether it exports a pack for review or also supports approved import. |
| Administration | Manage maintenance windows, review agent configuration or inspect management group settings. Show affected targets and record the outcome of approved changes. | First task, required SCOM role, audit record and recovery procedure. |
| Server deployment | Connect multiple clients to a network-hosted server. Preserve each caller's SCOM scope and verify it with differently scoped accounts. Provide an installer for setup, upgrades, rollback and removal. | Hosting model, identity provider, delegation mechanism and installer format. |

To propose a feature, describe the SCOM task and what the operator should be able to see or do. [Contributing](Contributing.md)
