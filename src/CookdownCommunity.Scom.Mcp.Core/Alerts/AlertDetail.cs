using System;
using System.Collections.Generic;
using System.ComponentModel;
using CookdownCommunity.Scom.Mcp.Core.Knowledge;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// Everything SCOM holds about one alert.
/// </summary>
/// <remarks>
/// The counterpart to <see cref="AlertRecord"/>, which is deliberately thin because a query
/// returns many of them. This is fetched one at a time, so it can afford the description, the
/// context that tripped the threshold, the audit trail and the management pack's own knowledge
/// article — which together are what the console shows an operator who double-clicks an alert.
/// </remarks>
public sealed class AlertDetail
{
    [Description("The alert's headline fields, the same ones scom_query_alerts returns.")]
    public AlertRecord Alert { get; set; } = new AlertRecord();

    [Description("The alert's description with its parameters substituted, as the console displays it. This is the sentence that says what actually happened.")]
    public string? Description { get; set; }

    [Description("The alert's category, e.g. 'PerformanceHealth' or 'AvailabilityHealth'.")]
    public string? Category { get; set; }

    [Description("Display name of the monitor or rule that raised the alert.")]
    public string? SourceWorkflowName { get; set; }

    [Description("Identifier of that monitor or rule. For a monitor alert this is also where the health tree for the affected object is rooted.")]
    public Guid? SourceWorkflowId { get; set; }

    [Description("The management pack the monitor or rule came from, which is who to talk to about tuning it.")]
    public string? ManagementPackName { get; set; }

    [Description("Identifier of the monitored object the alert was raised against. Pass it to scom_get_health to see why that object is unhealthy.")]
    public Guid MonitoringObjectId { get; set; }

    [Description("The computer the alert was raised on behalf of, where SCOM knows one.")]
    public string? PrincipalName { get; set; }

    [Description("When SCOM stored the alert (UTC), which can trail when it was raised on a busy management group.")]
    public DateTime? TimeAddedUtc { get; set; }

    [Description("When the alert was resolved (UTC). Null while it is still open.")]
    public DateTime? TimeResolvedUtc { get; set; }

    [Description("Who resolved the alert.")]
    public string? ResolvedBy { get; set; }

    [Description("Who last changed the alert.")]
    public string? LastModifiedBy { get; set; }

    [Description("The ticket the alert is linked to, where a connector or an operator set one.")]
    public string? TicketId { get; set; }

    [Description("The alert's custom fields, keyed by field name, with empty ones omitted. What these mean is site-specific: many organisations use them for routing, ownership or ticket references.")]
    public IReadOnlyDictionary<string, string> CustomFields { get; set; } = new Dictionary<string, string>();

    [Description("The data that tripped the monitor or rule, as SCOM captured it — for a threshold, the sampled value. XML, and possibly cut short; absent unless asked for.")]
    public string? Context { get; set; }

    [Description("The management pack's product knowledge for the monitor or rule, rendered as Markdown: what the alert means and what to do about it. Null when the pack ships none.")]
    public KnowledgeArticle? Knowledge { get; set; }

    [Description("Every change made to the alert since it was raised, newest first.")]
    public IReadOnlyList<AlertHistoryEntry> History { get; set; } = new List<AlertHistoryEntry>();
}
