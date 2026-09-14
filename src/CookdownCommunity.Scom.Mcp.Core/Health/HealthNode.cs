using System;
using System.ComponentModel;
using CookdownCommunity.Scom.Mcp.Core.Entities;

namespace CookdownCommunity.Scom.Mcp.Core.Health;

/// <summary>One monitor in an object's health tree — a single row of the console's Health Explorer.</summary>
public sealed class HealthNode
{
    [Description("The monitor's name as shown in Health Explorer, e.g. 'Logical Disk Free Space'.")]
    public string MonitorDisplayName { get; set; } = string.Empty;

    [Description("The monitor's internal name, which identifies it uniquely across management packs.")]
    public string? MonitorName { get; set; }

    [Description("Identifier of the monitor, for use with scom_get_state_changes.")]
    public Guid MonitorId { get; set; }

    [Description("This monitor's own health state, before any roll-up to its parent.")]
    public EntityHealthState HealthState { get; set; }

    [Description("The monitor's operational state, which names the condition rather than its severity, e.g. 'Over Threshold'.")]
    public string? OperationalState { get; set; }

    [Description("When this monitor last changed state (UTC). Null if it has never run.")]
    public DateTime? LastModifiedUtc { get; set; }

    [Description("Depth in the health tree. 0 is the object's overall state; each level below is a monitor rolling up into the one above.")]
    public int Depth { get; set; }

    [Description("Description of what the monitor watches, where the management pack author supplied one.")]
    public string? MonitorDescription { get; set; }
}
