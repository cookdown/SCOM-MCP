using System;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>One object's current maintenance window.</summary>
public sealed class MaintenanceModeRecord
{
    [Description("Identifier of the object in maintenance mode.")]
    public Guid EntityId { get; set; }

    [Description("Name of the object in maintenance mode, as shown in the operations console.")]
    public string EntityDisplayName { get; set; } = string.Empty;

    [Description("Where the object is hosted, which tells two identically named objects apart.")]
    public string? EntityPath { get; set; }

    [Description("When maintenance mode started (UTC).")]
    public DateTime StartTimeUtc { get; set; }

    [Description("When maintenance mode is scheduled to end (UTC). Monitoring resumes shortly after this, so anything still broken will alert then.")]
    public DateTime ScheduledEndTimeUtc { get; set; }

    [Description("The reason chosen when maintenance mode was set, e.g. 'PlannedOther' or 'UnplannedOther'.")]
    public string? Reason { get; set; }

    [Description("The comment left by whoever set maintenance mode. Often the only record of why.")]
    public string? Comments { get; set; }

    [Description("The account that last changed this maintenance window.")]
    public string? User { get; set; }

    [Description("When this maintenance window was last modified (UTC) — for example when someone extended it.")]
    public DateTime? LastModifiedUtc { get; set; }
}
