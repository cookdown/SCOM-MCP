using System;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Microsoft.EnterpriseManagement.Configuration;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>
/// The plain facts the alerts area keeps about one monitor in its cache (story 011 research R4):
/// immutable values, never the SDK's monitor object, so an entry is safe to share between callers.
/// </summary>
internal sealed class MonitorFacts
{
    /// <summary>
    /// Builds the facts from SCOM's monitor. No member that can be null is read without a check, so
    /// a monitor with no alert settings, optional in pack XML, never fails the build.
    /// </summary>
    public MonitorFacts(ManagementPackMonitor monitor)
    {
        Id = monitor.Id;
        Name = monitor.Name;
        DisplayName = NullIfEmpty(monitor.DisplayName);
        ManagementPack = AlertOperations.ToPackRef(monitor.GetManagementPack());
        Kind = MonitorKind(monitor);
        AutoResolve = monitor.AlertSettings is not null && monitor.AlertSettings.AutoResolve;
        UnitMonitorTypeId = monitor is ManagementPackUnitMonitor unit && unit.TypeID is not null ? unit.TypeID.Id : null;
    }

    public Guid Id { get; }

    public string Name { get; }

    /// <summary>The display name, or null when it is empty.</summary>
    public string? DisplayName { get; }

    public ManagementPackRef? ManagementPack { get; }

    /// <summary><c>unit</c>, <c>aggregate</c> or <c>dependency</c> from <see cref="ScomValues.MonitorKind"/>, or null.</summary>
    public string? Kind { get; }

    /// <summary>The pack's own <c>AlertSettings.AutoResolve</c>; false when the monitor has no alert settings.</summary>
    public bool AutoResolve { get; }

    /// <summary>For a unit monitor, its monitor type's ID; null otherwise.</summary>
    public Guid? UnitMonitorTypeId { get; }

    /// <summary>
    /// True when every fact equals <paramref name="other"/>'s, strings compared ordinally. The packs
    /// are compared by name, sealed and display name, never by reference: <see cref="ManagementPackRef"/>
    /// has no <c>Equals</c> override, and every fresh read builds a new one.
    /// </summary>
    public bool SameAs(MonitorFacts other)
    {
        return Id == other.Id
            && string.Equals(Name, other.Name, StringComparison.Ordinal)
            && string.Equals(DisplayName, other.DisplayName, StringComparison.Ordinal)
            && string.Equals(Kind, other.Kind, StringComparison.Ordinal)
            && AutoResolve == other.AutoResolve
            && UnitMonitorTypeId == other.UnitMonitorTypeId
            && SamePack(ManagementPack, other.ManagementPack);
    }

    private static bool SamePack(ManagementPackRef? a, ManagementPackRef? b)
    {
        if (a is null || b is null)
        {
            return a is null && b is null;
        }

        return string.Equals(a.Name, b.Name, StringComparison.Ordinal)
            && a.Sealed == b.Sealed
            && string.Equals(a.DisplayName, b.DisplayName, StringComparison.Ordinal);
    }
}
