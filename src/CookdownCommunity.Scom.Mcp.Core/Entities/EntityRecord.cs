using System;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Entities;

/// <summary>
/// A monitored object — a SCOM class instance — flattened for return to an MCP client.
/// </summary>
/// <remarks>
/// Deliberately narrow, like <see cref="Alerts.AlertRecord"/>: enough to recognise the object
/// and judge its health, plus the <see cref="Id"/> that every other tool accepts.
/// </remarks>
public sealed class EntityRecord
{
    [Description("Stable identifier for this object. Pass it to other tools instead of a name when a name matched more than one object.")]
    public Guid Id { get; set; }

    [Description("Name as shown in the operations console, e.g. 'SQL01.contoso.com' or 'C:'.")]
    public string DisplayName { get; set; } = string.Empty;

    [Description("Where the object is hosted, which is what tells two identically named objects apart — a disk called 'C:' on one server from a disk called 'C:' on another.")]
    public string? Path { get; set; }

    [Description("Path and name combined, as SCOM stores it internally.")]
    public string? FullName { get; set; }

    [Description("Rolled-up health: Success is healthy, Warning and Error are not, and Uninitialized means no monitor has reported yet.")]
    public EntityHealthState HealthState { get; set; }

    [Description("When the health state last changed (UTC). Null if it has never been set.")]
    public DateTime? HealthStateLastModifiedUtc { get; set; }

    [Description("True when the object is in maintenance mode, and therefore not alerting.")]
    public bool InMaintenanceMode { get; set; }

    [Description("False when SCOM is not currently receiving data for the object — a grey object in the console.")]
    public bool IsAvailable { get; set; }
}
