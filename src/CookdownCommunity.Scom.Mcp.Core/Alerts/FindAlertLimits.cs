using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

public static class FindAlertLimits
{
    public const int MinimumPageSize = 1;
    public const int DefaultPageSize = 25;
    public const int MaximumPageSize = 200;
    public const int SavedResultSeconds = 300;
    public const int MaximumResolutionState = byte.MaxValue;

    public static readonly TimeSpan SavedResultLifetime = TimeSpan.FromSeconds(SavedResultSeconds);
}
