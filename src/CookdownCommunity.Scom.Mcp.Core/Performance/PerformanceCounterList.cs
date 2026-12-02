using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The performance counters SCOM holds for one object, or for the object's computer and everything
/// on it (<c>scom_list_performance_counters</c>).
/// </summary>
/// <remarks>
/// Names, labels, rule names and failure reasons are text from SCOM, returned as data. Times are
/// UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class PerformanceCounterList
{
    public PerformanceCounterList(
        Guid objectId,
        string scope,
        IReadOnlyList<PerformanceCounterOwner> objects,
        PerformanceCounterTotals totals,
        bool truncated,
        string? nameFilter = null,
        PerformanceComputer? computer = null,
        bool? objectsCut = null,
        bool? seriesCut = null,
        PerformanceCounterEmpty? empty = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        ObjectId = objectId;
        Scope = scope;
        NameFilter = nameFilter;
        Computer = computer;
        Objects = objects;
        Totals = totals;
        Truncated = truncated;
        ObjectsCut = objectsCut;
        SeriesCut = seriesCut;
        Empty = empty;
        Unavailable = unavailable;
    }

    /// <summary>The requested object's ID.</summary>
    public Guid ObjectId { get; }

    /// <summary>The <c>scope</c> used: <see cref="PerformanceCounterScope.Object"/> or <see cref="PerformanceCounterScope.Computer"/>.</summary>
    public string Scope { get; }

    /// <summary>The <c>nameFilter</c> given, or null when the call gave none.</summary>
    public string? NameFilter { get; }

    /// <summary>The object's computer, or the reason none was found; null for <c>scope: object</c>, or when the read failed.</summary>
    public PerformanceComputer? Computer { get; }

    /// <summary>
    /// The owners with at least one returned row: the requested object first, then the computer,
    /// then the rest by display name, ignoring case, then by ID. Empty when no row was returned.
    /// </summary>
    public IReadOnlyList<PerformanceCounterOwner> Objects { get; }

    /// <summary>The counts of objects and rows read, matched and returned.</summary>
    public PerformanceCounterTotals Totals { get; }

    /// <summary>True exactly when <see cref="PerformanceCounterTotals.SeriesMatched"/> exceeds <see cref="PerformanceCounterTotals.Returned"/>.</summary>
    public bool Truncated { get; }

    /// <summary>True when the set reached <see cref="PerformanceCounterLimits.MaximumObjects"/> and more were reached; null otherwise.</summary>
    public bool? ObjectsCut { get; }

    /// <summary>True when the series read stopped at <see cref="PerformanceCounterLimits.MaximumSeriesRead"/> rows; null otherwise.</summary>
    public bool? SeriesCut { get; }

    /// <summary>Why a <c>scope: object</c> result has no rows, only when its series read succeeded with none; null otherwise.</summary>
    public PerformanceCounterEmpty? Empty { get; }

    /// <summary>The parts SCOM could not read, or null when every part was read.</summary>
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
