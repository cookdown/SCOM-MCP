# Tools

Ask “What SCOM tools are installed?” The assistant can call `scom_get_help` with `{}` even when SCOM is unreachable. For one tool's help, pass its exact name, for example `{"toolName":"scom_list_recent_alerts"}`.

The host's launch options determine the installed list. The two write tools require opt-in. SQL warehouse history is enabled by default and can be disabled independently. [Host options](Getting-Started.md#choose-host-options)

Each reference shows the parameters for an MCP `tools/call` request. Replace example GUIDs with IDs from your management group. For prompts and console checks, see the [operator walkthroughs](Operations.md).

| Tool | What it does | SCOM impact |
| --- | --- | --- |
| [`scom_get_help`](Get-Help.md) | Lists installed tools or explains how to use one. | Offline |
| [`scom_test_connection`](Test-Connection.md) | Identifies the connected management group and effective account. | Read-only |
| [`scom_get_overview`](Get-Overview.md) | Counts open alerts visible across the management group. | Read-only |
| [`scom_list_recent_alerts`](List-Recent-Alerts.md) | Lists alerts by the time they were raised, including Closed alerts. | Read-only |
| [`scom_find_alerts`](Find-Alerts.md) | Finds active alerts of any age by default, with optional state, severity, name, entity and raised-time filters. | Read-only |
| [`scom_get_alert`](Get-Alert.md) | Reads an alert and its raising workflow, with options for context, history, knowledge and custom fields. | Read-only |
| [`scom_list_resolution_states`](List-Resolution-States.md) | Looks up the management group's resolution codes and names. | Read-only |
| [`scom_get_alert_actions`](Get-Alert-Actions.md) | Lists the actions available for an alert. | Read-only |
| [`scom_update_alert`](Update-Alert.md) | Updates fields or adds a history comment to one alert. | Write opt-in |
| [`scom_execute_action`](Execute-Action.md) | Previews a task, diagnostic or recovery and can run the approved preview. | Write opt-in |
| [`scom_find_objects`](Find-Monitored-Objects.md#search-across-the-management-group) | Finds estate-wide monitored objects by name, path, class, health or maintenance mode. | Read-only |
| [`scom_find_monitoring_inventory`](Find-Monitoring-Inventory.md) | Finds monitored computers by name and lists discovered objects beneath a selected server. | Read-only |
| [`scom_get_object`](Get-Object.md) | Reads a monitored object's health, class and maintenance state. | Read-only |
| [`scom_get_object_health_tree`](Get-Object-Health-Tree.md) | Traces an object's stored Warning and Error monitor states. | Read-only |
| [`scom_get_health`](Get-Object-Health-Tree.md#local-health-explorer-hierarchy) | Reads the local Health Explorer hierarchy, with optional healthy branches. | Read-only |
| [`scom_get_state_changes`](Get-Object-Health-Tree.md#monitor-transitions) | Reads retained state transitions by monitor, including transitions hidden by unchanged aggregate health. | Read-only |
| [`scom_get_group_health`](Get-Group-Health.md) | Reads health for the visible direct members of a known group. | Read-only |
| [`scom_list_maintenance`](List-Maintenance.md) | Lists current maintenance windows with optional name and scheduled-end filters. | Read-only |
| [`scom_get_timeline`](Get-Timeline.md) | Shows retained events and changes around an alert or object. | Read-only |
| [`scom_get_object_effective_monitoring`](Get-Object-Effective-Monitoring.md) | Shows applicable rules and monitors, their effective Enabled settings and winning Enabled overrides. | Read-only |
| [`scom_get_workflow`](Get-Workflow.md) | Reads the definition and available knowledge for a rule or monitor. | Read-only |
| [`scom_find_management_packs`](Find-Management-Packs.md) | Finds installed management packs by name or ID. | Read-only |
| [`scom_list_performance_counters`](List-Performance-Counters.md) | Finds collected counters and identifies the object that owns each series. | Read-only |
| [`scom_get_performance_data`](Get-Performance-Data.md) | Reads the values collected for one performance series over a time window. | Read-only |
| [`scom_get_performance_series`](Get-Performance-Data.md#sql-warehouse-performance-history) | Reads historical values by counter name over raw, hourly or daily warehouse views. | Optional SQL read |
| [`scom_get_management_group_status`](Get-Management-Group-Status.md) | Shows management server health, open alert counts and group-wide agent counts. | Read-only |
