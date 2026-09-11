namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>Matches the SDK's numeric values.</summary>
public enum AlertSeverity
{
    Information = 0,
    Warning = 1,
    Critical = 2,
}

/// <summary>Matches the SDK's numeric values.</summary>
public enum AlertPriority
{
    Low = 0,
    Medium = 1,
    High = 2,
}

/// <summary>
/// The only two guaranteed to exist; deployments add their own, so tools take raw integers.
/// </summary>
public enum AlertResolutionState
{
    New = 0,
    Closed = 255,
}
