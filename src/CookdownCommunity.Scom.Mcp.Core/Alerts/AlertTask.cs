using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>One agent task for an alert's object.</summary>
/// <remarks>Names and descriptions are text from SCOM, returned as data.</remarks>
public sealed class AlertTask
{
    public AlertTask(
        Guid id,
        string name,
        ManagementPackRef managementPack,
        AlertClassRef target,
        bool enabled,
        int timeoutSeconds,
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
        Target = target;
        Enabled = enabled;
        TimeoutSeconds = timeoutSeconds;
    }

    /// <summary>The task's ID.</summary>
    public Guid Id { get; }

    /// <summary>The task's name.</summary>
    public string Name { get; }

    /// <summary>The task's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The task's description, cut at <see cref="AlertActionLimits.MaximumDescriptionLength"/>, or null when empty.</summary>
    public string? Description { get; }

    /// <summary>True when <see cref="Description"/> was cut; null otherwise.</summary>
    public bool? DescriptionCut { get; }

    /// <summary>The task's management pack.</summary>
    public ManagementPackRef ManagementPack { get; }

    /// <summary>The task's target class; ID only when the class can't be read.</summary>
    public AlertClassRef Target { get; }

    /// <summary>The pack's own setting. Overrides are not applied.</summary>
    public bool Enabled { get; }

    /// <summary>The task's timeout, in seconds.</summary>
    public int TimeoutSeconds { get; }
}
