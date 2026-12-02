using System;
using System.Collections.Generic;
using System.Linq;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The normalized query scope stored with each saved alert traversal.</summary>
public sealed class AlertSearchFilters
{
    public const int MaximumLookbackHours = 87600;

    public AlertSearchFilters(int? resolutionState, int[]? resolutionStates, int[]? severities,
        string? nameContains, string? entityDisplayName, int? raisedWithinHours)
    {
        ResolutionState = resolutionState;
        ResolutionStates = Normalize(resolutionStates);
        Severities = Normalize(severities);
        NameContains = Normalize(nameContains);
        EntityDisplayName = Normalize(entityDisplayName);
        RaisedWithinHours = raisedWithinHours;
    }

    public int? ResolutionState { get; }
    public IReadOnlyList<int> ResolutionStates { get; }
    public IReadOnlyList<int> Severities { get; }
    public string? NameContains { get; }
    public string? EntityDisplayName { get; }
    public int? RaisedWithinHours { get; }

    public bool MatchesScope(AlertSearchFilters other) =>
        ResolutionState == other.ResolutionState && ResolutionStates.SequenceEqual(other.ResolutionStates) &&
        Severities.SequenceEqual(other.Severities) && NameContains == other.NameContains &&
        EntityDisplayName == other.EntityDisplayName && RaisedWithinHours == other.RaisedWithinHours;

    private static IReadOnlyList<int> Normalize(int[]? values) =>
        Array.AsReadOnly(values?.Distinct().OrderBy(value => value).ToArray() ?? Array.Empty<int>());

    private static string? Normalize(string? value) => string.IsNullOrWhiteSpace(value) ? null : value!.Trim();
}
