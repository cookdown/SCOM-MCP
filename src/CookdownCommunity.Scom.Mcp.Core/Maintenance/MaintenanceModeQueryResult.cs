using System.Collections.Generic;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>Everything currently in maintenance mode, soonest to leave it first.</summary>
public sealed class MaintenanceModeQueryResult
{
    [Description("Objects in maintenance mode, ordered by scheduled end time so whatever resumes monitoring first comes first.")]
    public IReadOnlyList<MaintenanceModeRecord> MaintenanceWindows { get; set; } = new List<MaintenanceModeRecord>();

    [Description("How many maintenance windows are in this result.")]
    public int Count { get; set; }

    [Description("True when the limit cut the result short.")]
    public bool Truncated { get; set; }

    [Description("The criteria expression executed, for debugging.")]
    public string Criteria { get; set; } = string.Empty;
}
