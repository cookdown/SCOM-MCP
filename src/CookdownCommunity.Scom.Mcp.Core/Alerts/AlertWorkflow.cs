using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The monitor or rule that raised an alert. When the workflow no longer exists, only
/// <see cref="Kind"/> and <see cref="Id"/> are set.
/// </summary>
/// <remarks>Names are text from SCOM, returned as data.</remarks>
public sealed class AlertWorkflow
{
    /// <summary>The <see cref="Kind"/> of a monitor.</summary>
    public const string MonitorKind = "monitor";

    /// <summary>The <see cref="Kind"/> of a rule.</summary>
    public const string RuleKind = "rule";

    public AlertWorkflow(string kind, Guid id, string? name = null, string? displayName = null, ManagementPackRef? managementPack = null)
    {
        Kind = kind;
        Id = id;
        Name = name;
        DisplayName = displayName;
        ManagementPack = managementPack;
    }

    /// <summary><c>monitor</c> when SCOM marks the alert as a monitor alert, otherwise <c>rule</c>.</summary>
    public string Kind { get; }

    /// <summary>The workflow's ID, as stored on the alert.</summary>
    public Guid Id { get; }

    /// <summary>The workflow's name, or null when it no longer exists.</summary>
    public string? Name { get; }

    /// <summary>The workflow's display name, or null when it no longer exists or has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The management pack the workflow comes from, or null when the workflow no longer exists.</summary>
    public ManagementPackRef? ManagementPack { get; }
}
