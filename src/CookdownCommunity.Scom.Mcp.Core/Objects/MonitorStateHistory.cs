using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public sealed class LocalMonitorTree(MonitoredObjectMatch entity, bool includesHealthy, int maxDepth, int limit,
    IReadOnlyList<LocalMonitorNode> nodes, bool stateAvailable, int prunedBranches, bool depthLimitReached, bool nodeLimitReached)
{
    public MonitoredObjectMatch Entity { get; } = entity;
    public bool IncludesHealthy { get; } = includesHealthy;
    public int MaxDepth { get; } = maxDepth;
    public int Limit { get; } = limit;
    public IReadOnlyList<LocalMonitorNode> Nodes { get; } = nodes;
    public int Count => Nodes.Count;
    public bool StateAvailable { get; } = stateAvailable;
    public int PrunedBranches { get; } = prunedBranches;
    public bool DepthLimitReached { get; } = depthLimitReached;
    public bool NodeLimitReached { get; } = nodeLimitReached;
    public bool Truncated => DepthLimitReached || NodeLimitReached;
}

public sealed class LocalMonitorNode(Guid monitorId, string? monitorName, string? monitorDisplayName,
    string? monitorDescription, string healthState, string? operationalState, DateTime? lastModified, int depth)
{
    public Guid MonitorId { get; } = monitorId;
    public string? MonitorName { get; } = monitorName;
    public string? MonitorDisplayName { get; } = monitorDisplayName;
    public string? MonitorDescription { get; } = monitorDescription;
    public string HealthState { get; } = healthState;
    public string? OperationalState { get; } = operationalState;
    public DateTime? LastModified { get; } = lastModified;
    public int Depth { get; } = depth;
}

public sealed class MonitorStateHistory(MonitoredObjectMatch entity, DateTime from, DateTime to,
    bool stateAvailable, int matchingMonitors, IReadOnlyList<HistoryMonitorRef> monitorsExamined,
    IReadOnlyList<HistoryMonitorRef> monitorsWithoutHistory, IReadOnlyList<MonitorTransition> stateChanges, bool eventLimitReached)
{
    public MonitoredObjectMatch Entity { get; } = entity;
    public DateTime From { get; } = from;
    public DateTime To { get; } = to;
    public bool StateAvailable { get; } = stateAvailable;
    public int MatchingMonitors { get; } = matchingMonitors;
    public IReadOnlyList<HistoryMonitorRef> MonitorsExamined { get; } = monitorsExamined;
    public IReadOnlyList<HistoryMonitorRef> MonitorsWithoutHistory { get; } = monitorsWithoutHistory;
    public IReadOnlyList<MonitorTransition> StateChanges { get; } = stateChanges;
    public int Count => StateChanges.Count;
    public bool EventLimitReached { get; } = eventLimitReached;
    public bool MonitorLimitReached => MatchingMonitors > MonitorsExamined.Count;
    public bool Truncated => EventLimitReached || MonitorLimitReached;
}

public sealed class HistoryMonitorRef(Guid id, string name, string? displayName)
{
    public Guid Id { get; } = id;
    public string Name { get; } = name;
    public string? DisplayName { get; } = displayName;
}

public sealed class MonitorTransition(Guid id, HistoryMonitorRef monitor, DateTime timeGenerated, string oldHealthState,
    string newHealthState, string? oldOperationalState, string? newOperationalState)
{
    public Guid Id { get; } = id;
    public HistoryMonitorRef Monitor { get; } = monitor;
    public DateTime TimeGenerated { get; } = timeGenerated;
    public string OldHealthState { get; } = oldHealthState;
    public string NewHealthState { get; } = newHealthState;
    public string? OldOperationalState { get; } = oldOperationalState;
    public string? NewOperationalState { get; } = newOperationalState;
}
