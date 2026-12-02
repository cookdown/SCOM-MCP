using System;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Host.Tools;

namespace CookdownCommunity.Scom.Mcp.Host;

internal sealed class HostCapabilities
{
    public HostCapabilities(bool writes, bool dataWarehouse)
    {
        Writes = writes;
        DataWarehouse = dataWarehouse;
    }

    public bool Writes { get; }

    public bool DataWarehouse { get; }

    // Some clients persist tools/list by server name and version across stdio launches.
    public string ServerVersion => ThisAssembly.Version + ((Writes, DataWarehouse) switch
    {
        (false, true) => string.Empty,
        (false, false) => "+sdk-only",
        (true, true) => "+writes",
        (true, false) => "+writes.sdk-only",
    });

    public bool Includes(McpServerToolAttribute tool) =>
        (tool.ReadOnly || Writes) && (tool.Name != WarehousePerformanceTools.ToolName || DataWarehouse);

    public string ServerInstructions =>
        "Use scom_get_help for the installed tool catalogue and examples. " +
        "Use scom_find_alerts for active alerts of any age, scom_list_recent_alerts for alerts by raised time, " +
        "and scom_get_alert for detail. Check scom_get_object_health_tree for monitor health and scom_list_maintenance for planned outages. " +
        "Use scom_list_performance_counters and scom_get_performance_data for recent operational samples. " +
        (DataWarehouse ? "Use scom_get_performance_series for SQL data warehouse history. SQL permissions apply independently of SCOM permissions. " : string.Empty) +
        (Writes
            ? "Use scom_get_alert_actions to discover applicable actions. scom_update_alert and scom_execute_action use the configured SCOM identity's permissions and require operator approval for the intended change."
            : "This host is read-only. Use scom_get_alert_actions to find the relevant routes in the Operations console.");
}
