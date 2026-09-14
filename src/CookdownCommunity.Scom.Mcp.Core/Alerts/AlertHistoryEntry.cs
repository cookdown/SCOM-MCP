using System;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>One change made to an alert after it was raised.</summary>
/// <remarks>
/// This is the audit trail behind an alert: who picked it up, who moved it through resolution
/// states, and what they said about it. For an alert that has been open a while it is usually
/// more informative than the alert itself.
/// </remarks>
public sealed class AlertHistoryEntry
{
    [Description("When the change was made (UTC).")]
    public DateTime TimeModifiedUtc { get; set; }

    [Description("The account that made the change. A connector name here means a third-party system changed it rather than a person.")]
    public string? ModifiedBy { get; set; }

    [Description("The comment left with the change, if any.")]
    public string? Comments { get; set; }

    [Description("The resolution state the alert was in after this change, as a SCOM number (0 = New, 255 = Closed).")]
    public int ResolutionState { get; set; }

    [Description("Name of that resolution state, resolved against this management group.")]
    public string? ResolutionStateName { get; set; }

    [Description("The alert's owner after this change.")]
    public string? Owner { get; set; }

    [Description("The ticket the alert was linked to, where a connector or an operator set one.")]
    public string? TicketId { get; set; }
}
