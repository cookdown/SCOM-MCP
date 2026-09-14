using System;
using System.ComponentModel;
using CookdownCommunity.Scom.Mcp.Core.Entities;

namespace CookdownCommunity.Scom.Mcp.Core.Health;

/// <summary>A single transition of one monitor from one health state to another.</summary>
public sealed class StateChangeRecord
{
    [Description("The monitor that changed state, as shown in Health Explorer.")]
    public string MonitorDisplayName { get; set; } = string.Empty;

    [Description("Identifier of the monitor that changed state.")]
    public Guid MonitorId { get; set; }

    [Description("The health state the monitor was in before this change.")]
    public EntityHealthState OldHealthState { get; set; }

    [Description("The health state the monitor moved to.")]
    public EntityHealthState NewHealthState { get; set; }

    [Description("The named condition the monitor was in before the change, e.g. 'Under Threshold'.")]
    public string? OldOperationalState { get; set; }

    [Description("The named condition the monitor moved to.")]
    public string? NewOperationalState { get; set; }

    [Description("When the change happened on the monitored system (UTC).")]
    public DateTime TimeGeneratedUtc { get; set; }
}
