using System.Collections.Generic;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The result of an alert query, including whether it was cut short by the limit.</summary>
public sealed class AlertQueryResult
{
    [Description("Matching alerts, newest first.")]
    public IReadOnlyList<AlertRecord> Alerts { get; set; } = new List<AlertRecord>();

    [Description("How many alerts are in this result.")]
    public int Count { get; set; }

    [Description("True when the limit cut the result short. Narrow the filter rather than treating the list as complete.")]
    public bool Truncated { get; set; }

    [Description("The criteria expression executed, for debugging.")]
    public string Criteria { get; set; } = string.Empty;
}
