using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>One recovery of the monitor that raised an alert.</summary>
/// <remarks>Names and descriptions are text from SCOM, returned as data.</remarks>
public sealed class AlertRecovery
{
    public AlertRecovery(
        Guid id,
        string name,
        ManagementPackRef managementPack,
        bool resetsMonitor,
        bool enabled,
        string? displayName = null,
        string? description = null,
        bool? descriptionCut = null,
        string? executeOnState = null,
        Guid? afterDiagnostic = null)
    {
        Id = id;
        Name = name;
        DisplayName = displayName;
        Description = description;
        DescriptionCut = descriptionCut;
        ManagementPack = managementPack;
        ExecuteOnState = executeOnState;
        AfterDiagnostic = afterDiagnostic;
        ResetsMonitor = resetsMonitor;
        Enabled = enabled;
    }

    /// <summary>The recovery's ID.</summary>
    public Guid Id { get; }

    /// <summary>The recovery's name.</summary>
    public string Name { get; }

    /// <summary>The recovery's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The recovery's description, cut at <see cref="AlertActionLimits.MaximumDescriptionLength"/>, or null when empty.</summary>
    public string? Description { get; }

    /// <summary>True when <see cref="Description"/> was cut; null otherwise.</summary>
    public bool? DescriptionCut { get; }

    /// <summary>The recovery's management pack.</summary>
    public ManagementPackRef ManagementPack { get; }

    /// <summary>The state it runs on, in story 007's words; null on a recovery chained to a diagnostic.</summary>
    public string? ExecuteOnState { get; }

    /// <summary>The ID of the diagnostic it is chained to, or null.</summary>
    public Guid? AfterDiagnostic { get; }

    /// <summary>Whether SCOM resets the monitor after the recovery runs.</summary>
    public bool ResetsMonitor { get; }

    /// <summary>The pack's own setting: true unless the pack says false. Overrides are not applied.</summary>
    public bool Enabled { get; }
}
