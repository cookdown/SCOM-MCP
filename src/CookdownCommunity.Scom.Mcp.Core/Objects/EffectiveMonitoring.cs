using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Alerts;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public static class EffectiveMonitoringLimits
{
    public const int Minimum = 1;
    public const int Default = 25;
    public const int Maximum = 200;
    public const int OverrideBudgetSeconds = 60;
}

public sealed class EffectiveMonitoring(
    ObjectRef @object,
    EffectiveMonitoringCounts counts,
    bool settingsEstablished,
    bool truncated,
    IReadOnlyList<EffectiveWorkflow> workflows,
    IReadOnlyList<UnavailablePart>? unavailable)
{
    public ObjectRef Object { get; } = @object;
    public EffectiveMonitoringCounts Counts { get; } = counts;
    public bool SettingsEstablished { get; } = settingsEstablished;
    public bool Truncated { get; } = truncated;
    public IReadOnlyList<EffectiveWorkflow> Workflows { get; } = workflows;
    public IReadOnlyList<UnavailablePart>? Unavailable { get; } = unavailable;
}

public sealed class EffectiveMonitoringCounts(
    int workflows, int? rules, int? monitors, int enabled, int disabled, int unknown, int overridden, int returned)
{
    public int Workflows { get; } = workflows;
    public int? Rules { get; } = rules;
    public int? Monitors { get; } = monitors;
    public int Enabled { get; } = enabled;
    public int Disabled { get; } = disabled;
    public int Unknown { get; } = unknown;
    public int Overridden { get; } = overridden;
    public int Returned { get; } = returned;
}

public sealed class EffectiveWorkflow(
    Guid id,
    string kind,
    string? monitorType,
    string name,
    string? displayName,
    ManagementPackRef managementPack,
    string effective,
    string defaultValue,
    string? effectiveValue,
    EffectiveMonitoringOverride? @override,
    string? unknownReason,
    string? reason)
{
    public Guid Id { get; } = id;
    public string Kind { get; } = kind;
    public string? MonitorType { get; } = monitorType;
    public string Name { get; } = name;
    public string? DisplayName { get; } = displayName;
    public ManagementPackRef ManagementPack { get; } = managementPack;
    public string Effective { get; } = effective;
    public string DefaultValue { get; } = defaultValue;
    public string? EffectiveValue { get; } = effectiveValue;
    public EffectiveMonitoringOverride? Override { get; } = @override;
    public string? UnknownReason { get; } = unknownReason;
    public string? Reason { get; } = reason;
}

public sealed class EffectiveMonitoringOverride(Guid id, string name, ManagementPackRef managementPack)
{
    public Guid Id { get; } = id;
    public string Name { get; } = name;
    public ManagementPackRef ManagementPack { get; } = managementPack;
}
