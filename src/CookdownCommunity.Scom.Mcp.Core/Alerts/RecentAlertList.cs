using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// Alerts raised at or after <see cref="Since"/> (UTC), newest <see cref="RecentAlert.TimeRaised"/>
/// first, then by <see cref="RecentAlert.Id"/>. <see cref="Truncated"/> is true when more were
/// raised in the window than <see cref="Alerts"/> holds.
/// </summary>
public sealed class RecentAlertList
{
    public RecentAlertList(DateTime since, int limit, bool truncated, IReadOnlyList<RecentAlert> alerts)
    {
        Since = since;
        Limit = limit;
        Truncated = truncated;
        Alerts = alerts;
    }

    /// <summary>The window start applied, UTC.</summary>
    public DateTime Since { get; }

    /// <summary>The limit applied.</summary>
    public int Limit { get; }

    /// <summary>Whether more alerts were raised in the window than <see cref="Alerts"/> holds.</summary>
    public bool Truncated { get; }

    /// <summary>At most <see cref="Limit"/> alerts, newest raised first.</summary>
    public IReadOnlyList<RecentAlert> Alerts { get; }
}
