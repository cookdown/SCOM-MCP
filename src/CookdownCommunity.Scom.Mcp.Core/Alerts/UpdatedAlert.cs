using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// An alert's stored values, read back from SCOM after <c>scom_update_alert</c> wrote it.
/// </summary>
/// <remarks>
/// <see cref="Name"/>, the text fields and the identities are text from SCOM, returned as data;
/// identities are as SCOM wrote them. Times are UTC with <see cref="DateTime.Kind"/>
/// <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class UpdatedAlert
{
    public UpdatedAlert(
        Guid id,
        string name,
        ResolutionStateRef resolutionState,
        DateTime lastModified,
        string lastModifiedBy,
        string? owner = null,
        string? ticketId = null,
        string? customField1 = null,
        string? customField2 = null,
        string? customField3 = null,
        string? customField4 = null,
        string? customField5 = null,
        string? customField6 = null,
        string? customField7 = null,
        string? customField8 = null,
        string? customField9 = null,
        string? customField10 = null,
        DateTime? timeResolved = null,
        string? resolvedBy = null)
    {
        Id = id;
        Name = name;
        ResolutionState = resolutionState;
        Owner = owner;
        TicketId = ticketId;
        CustomField1 = customField1;
        CustomField2 = customField2;
        CustomField3 = customField3;
        CustomField4 = customField4;
        CustomField5 = customField5;
        CustomField6 = customField6;
        CustomField7 = customField7;
        CustomField8 = customField8;
        CustomField9 = customField9;
        CustomField10 = customField10;
        LastModified = lastModified;
        LastModifiedBy = lastModifiedBy;
        TimeResolved = timeResolved;
        ResolvedBy = resolvedBy;
    }

    /// <summary>The alert's ID.</summary>
    public Guid Id { get; }

    /// <summary>The alert's name.</summary>
    public string Name { get; }

    /// <summary>The alert's resolution state, named from the catalogue copy the call used.</summary>
    public ResolutionStateRef ResolutionState { get; }

    /// <summary>The alert's owner, or null when it is empty.</summary>
    public string? Owner { get; }

    /// <summary>The alert's ticket ID, or null when it is empty.</summary>
    public string? TicketId { get; }

    /// <summary>Custom field 1, or null when it is empty.</summary>
    public string? CustomField1 { get; }

    /// <summary>Custom field 2, or null when it is empty.</summary>
    public string? CustomField2 { get; }

    /// <summary>Custom field 3, or null when it is empty.</summary>
    public string? CustomField3 { get; }

    /// <summary>Custom field 4, or null when it is empty.</summary>
    public string? CustomField4 { get; }

    /// <summary>Custom field 5, or null when it is empty.</summary>
    public string? CustomField5 { get; }

    /// <summary>Custom field 6, or null when it is empty.</summary>
    public string? CustomField6 { get; }

    /// <summary>Custom field 7, or null when it is empty.</summary>
    public string? CustomField7 { get; }

    /// <summary>Custom field 8, or null when it is empty.</summary>
    public string? CustomField8 { get; }

    /// <summary>Custom field 9, or null when it is empty.</summary>
    public string? CustomField9 { get; }

    /// <summary>Custom field 10, or null when it is empty.</summary>
    public string? CustomField10 { get; }

    /// <summary>When the alert was last changed, UTC.</summary>
    public DateTime LastModified { get; }

    /// <summary>Who last changed the alert, as SCOM wrote it.</summary>
    public string LastModifiedBy { get; }

    /// <summary>When the alert was resolved, UTC, or null when SCOM holds none (an alert that is not closed).</summary>
    public DateTime? TimeResolved { get; }

    /// <summary>Who resolved the alert, as SCOM wrote it, or null when SCOM holds none (an alert that is not closed).</summary>
    public string? ResolvedBy { get; }
}
