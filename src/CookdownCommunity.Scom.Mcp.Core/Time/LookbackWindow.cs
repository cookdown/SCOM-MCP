using System;

namespace CookdownCommunity.Scom.Mcp.Core.Time;

/// <summary>
/// Bounds how far back a query may reach.
/// </summary>
/// <remarks>
/// "Everything you have" arrives from a model as int.MaxValue, where AddHours throws outright
/// and anything past ~2.3M hours predates 1753, which SQL Server's datetime cannot hold.
/// </remarks>
public static class LookbackWindow
{
    /// <summary>Longer than any daily aggregate retention in use, and safely inside SQL datetime.</summary>
    public const int MaxHours = 24 * 365 * 10;

    public static int Clamp(int hours) => Math.Min(Math.Max(hours, 1), MaxHours);

    public static int ClampOrDefault(int? hours, int defaultHours) =>
        Clamp(hours is > 0 ? hours.Value : defaultHours);
}
