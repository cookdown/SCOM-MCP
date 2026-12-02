using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>Independent counts of the management group's visible open alerts.</summary>
public sealed class ScomOverview(string managementGroup, int hours, DateTime since,
    ScomOverviewCounts? counts, IReadOnlyList<UnavailablePart>? unavailable)
{
    public string ManagementGroup { get; } = managementGroup;
    public int Hours { get; } = hours;
    public DateTime Since { get; } = since;
    public ScomOverviewCounts? Counts { get; } = counts;
    public IReadOnlyList<UnavailablePart>? Unavailable { get; } = unavailable;
}

public sealed class ScomOverviewCounts(int? open, int? openRaisedSince, int? openError)
{
    public int? Open { get; } = open;
    public int? OpenRaisedSince { get; } = openRaisedSince;
    public int? OpenError { get; } = openError;
}
