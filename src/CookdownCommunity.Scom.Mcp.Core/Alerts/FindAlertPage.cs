using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>One bounded page of an alert collection captured under fixed filters.</summary>
public sealed class FindAlertPage
{
    public FindAlertPage(string managementGroup, int? resolutionState, DateTime captureStartedAtUtc,
        DateTime captureCompletedAtUtc, int limit, int total, string? nextCursor, IReadOnlyList<RecentAlert> alerts,
        IReadOnlyList<int>? resolutionStates = null)
    {
        ManagementGroup = managementGroup;
        ResolutionState = resolutionState;
        ResolutionStates = resolutionStates;
        CaptureStartedAtUtc = captureStartedAtUtc;
        CaptureCompletedAtUtc = captureCompletedAtUtc;
        Limit = limit;
        Total = total;
        NextCursor = nextCursor;
        Alerts = alerts;
    }

    public string ManagementGroup { get; }
    public string Predicate => ResolutionState.HasValue ? "exact" : ResolutionStates is not null ? "selected" : "nonClosed";
    public int? ResolutionState { get; }
    public IReadOnlyList<int>? ResolutionStates { get; }
    public DateTime CaptureStartedAtUtc { get; }
    public DateTime CaptureCompletedAtUtc { get; }
    public DateTime ExpiresAtUtc => CaptureStartedAtUtc + FindAlertLimits.SavedResultLifetime;
    public bool Saved { get; } = true;
    public int Limit { get; }
    public int Returned => Alerts.Count;
    public int Total { get; }
    public bool Complete => NextCursor is null;
    public string? NextCursor { get; }
    public IReadOnlyList<RecentAlert> Alerts { get; }
}
