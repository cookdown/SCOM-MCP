using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>One diagnostic of the monitor that raised an alert.</summary>
/// <remarks>Names and descriptions are text from SCOM, returned as data.</remarks>
public sealed class AlertDiagnostic
{
    public AlertDiagnostic(
        Guid id,
        string name,
        ManagementPackRef managementPack,
        string executeOnState,
        bool enabled,
        string? displayName = null,
        string? description = null,
        bool? descriptionCut = null)
    {
        Id = id;
        Name = name;
        DisplayName = displayName;
        Description = description;
        DescriptionCut = descriptionCut;
        ManagementPack = managementPack;
        ExecuteOnState = executeOnState;
        Enabled = enabled;
    }

    /// <summary>The diagnostic's ID.</summary>
    public Guid Id { get; }

    /// <summary>The diagnostic's name.</summary>
    public string Name { get; }

    /// <summary>The diagnostic's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The diagnostic's description, cut at <see cref="AlertActionLimits.MaximumDescriptionLength"/>, or null when empty.</summary>
    public string? Description { get; }

    /// <summary>True when <see cref="Description"/> was cut; null otherwise.</summary>
    public bool? DescriptionCut { get; }

    /// <summary>The diagnostic's management pack.</summary>
    public ManagementPackRef ManagementPack { get; }

    /// <summary>The state it runs on, in story 007's words.</summary>
    public string ExecuteOnState { get; }

    /// <summary>The pack's own setting: true unless the pack says false. Overrides are not applied.</summary>
    public bool Enabled { get; }
}
