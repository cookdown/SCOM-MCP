using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

/// <summary>
/// One alert, explained: what it is, which object raised it, which monitor or rule raised it, and
/// the data that triggered it.
/// </summary>
/// <remarks>
/// <see cref="Name"/>, <see cref="Description"/>, <see cref="Owner"/> and the context are text
/// from SCOM, returned as data. Both times are UTC with <see cref="DateTime.Kind"/>
/// <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class AlertDetail
{
    public AlertDetail(
        Guid id,
        string name,
        string description,
        string severity,
        string priority,
        ResolutionStateRef resolutionState,
        DateTime timeRaised,
        DateTime lastModified,
        int repeatCount,
        AlertSource source,
        AlertWorkflow raisedBy,
        AlertContext? context = null,
        string? owner = null,
        string? category = null,
        DateTime? timeAdded = null,
        DateTime? timeResolved = null,
        string? resolvedBy = null,
        string? lastModifiedBy = null,
        string? ticketId = null,
        IReadOnlyDictionary<string, string>? customFields = null,
        AlertKnowledge? knowledge = null,
        IReadOnlyList<AlertHistoryEntry>? history = null,
        bool? historyTruncated = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        Id = id;
        Name = name;
        Description = description;
        Severity = severity;
        Priority = priority;
        ResolutionState = resolutionState;
        TimeRaised = timeRaised;
        LastModified = lastModified;
        RepeatCount = repeatCount;
        Owner = owner;
        Source = source;
        RaisedBy = raisedBy;
        Context = context;
        Category = category;
        TimeAdded = timeAdded;
        TimeResolved = timeResolved;
        ResolvedBy = resolvedBy;
        LastModifiedBy = lastModifiedBy;
        TicketId = ticketId;
        CustomFields = customFields;
        Knowledge = knowledge;
        History = history;
        HistoryTruncated = historyTruncated;
        Unavailable = unavailable;
    }

    /// <summary>The alert's ID.</summary>
    public Guid Id { get; }

    /// <summary>The alert's name with its parameters filled in, as the console shows it.</summary>
    public string Name { get; }

    /// <summary>The alert's description with its parameters filled in, as the console shows it.</summary>
    public string Description { get; }

    /// <summary>The severity's name, or its number when SCOM reports an unknown value.</summary>
    public string Severity { get; }

    /// <summary>The priority's name, or its number when SCOM reports an unknown value.</summary>
    public string Priority { get; }

    /// <summary>The alert's resolution state.</summary>
    public ResolutionStateRef ResolutionState { get; }

    /// <summary>When the alert was raised, UTC.</summary>
    public DateTime TimeRaised { get; }

    /// <summary>When the alert was last modified, UTC.</summary>
    public DateTime LastModified { get; }

    /// <summary>How many times the alert has repeated since it was raised.</summary>
    public int RepeatCount { get; }

    /// <summary>The alert's owner, or null when it has none.</summary>
    public string? Owner { get; }

    /// <summary>The object the alert was raised on.</summary>
    public AlertSource Source { get; }

    /// <summary>The monitor or rule that raised the alert.</summary>
    public AlertWorkflow RaisedBy { get; }

    /// <summary>The data that triggered the alert, capped at <see cref="AlertContext.MaximumLength"/>.</summary>
    public AlertContext? Context { get; }

    public string? Category { get; }
    public DateTime? TimeAdded { get; }
    public DateTime? TimeResolved { get; }
    public string? ResolvedBy { get; }
    public string? LastModifiedBy { get; }
    public string? TicketId { get; }

    /// <summary>Only populated custom fields, when requested.</summary>
    public IReadOnlyDictionary<string, string>? CustomFields { get; }

    /// <summary>The rendered article, when requested and available.</summary>
    public AlertKnowledge? Knowledge { get; }

    /// <summary>At most 200 audit rows, newest first, when requested.</summary>
    public IReadOnlyList<AlertHistoryEntry>? History { get; }
    public bool? HistoryTruncated { get; }
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
