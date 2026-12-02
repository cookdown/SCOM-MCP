using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public sealed class ManagementGroupStatus(
    IReadOnlyList<ManagementServerStatus>? managementServers,
    ManagementAgentCounts? agents,
    IReadOnlyList<UnavailablePart>? unavailable)
{
    public IReadOnlyList<ManagementServerStatus>? ManagementServers { get; } = managementServers;
    public ManagementAgentCounts? Agents { get; } = agents;
    public IReadOnlyList<UnavailablePart>? Unavailable { get; } = unavailable;
}

public sealed class ManagementServerStatus(
    string displayName,
    Guid computerId,
    Guid? healthServiceId,
    string? state,
    bool? isAvailable,
    string? reportedVersion,
    ManagementServerAlertCounts? openAlerts)
{
    public string DisplayName { get; } = displayName;
    public Guid ComputerId { get; } = computerId;
    public Guid? HealthServiceId { get; } = healthServiceId;
    public string? State { get; } = state;
    public bool? IsAvailable { get; } = isAvailable;
    public string? ReportedVersion { get; } = reportedVersion;
    public ManagementServerAlertCounts? OpenAlerts { get; } = openAlerts;
}

public sealed class ManagementServerAlertCounts(int error, int warning, int information)
{
    public int Error { get; } = error;
    public int Warning { get; } = warning;
    public int Information { get; } = information;
}

public sealed class ManagementAgentCounts(
    int total, int available, int notAvailable, int success, int warning, int error, int uninitialized, int inMaintenance)
{
    public int Total { get; } = total;
    public int Available { get; } = available;
    public int NotAvailable { get; } = notAvailable;
    public int Success { get; } = success;
    public int Warning { get; } = warning;
    public int Error { get; } = error;
    public int Uninitialized { get; } = uninitialized;
    public int InMaintenance { get; } = inMaintenance;
}
