using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>How one source's read went: its status, how many entries it returned and what it covers.</summary>
public sealed class TimelineSourceSummary
{
    /// <summary>The status when every entry in the window was returned.</summary>
    public const string Complete = "complete";

    /// <summary>The status when a limit left entries out.</summary>
    public const string CutShort = "cutShort";

    /// <summary>The status when nothing was found in the window.</summary>
    public const string None = "none";

    /// <summary>The status when the read failed.</summary>
    public const string Failed = "failed";

    /// <summary>The status when the read did not finish within <see cref="TimelineLimits.SourceTimeLimitSeconds"/>.</summary>
    public const string TimedOut = "timedOut";

    /// <summary>The source of alerts raised and resolved.</summary>
    public const string Alerts = "alerts";

    /// <summary>The source of collected events.</summary>
    public const string Events = "events";

    /// <summary>The source of health changes of each object's top monitor.</summary>
    public const string StateChanges = "stateChanges";

    /// <summary>The source of maintenance windows.</summary>
    public const string Maintenance = "maintenance";

    /// <summary>The source of task runs.</summary>
    public const string Tasks = "tasks";

    /// <summary>
    /// Every source name, in the order sources are read and reported. The Host uses it for the
    /// default and for validation.
    /// </summary>
    public static readonly IReadOnlyList<string> AllSources = Array.AsReadOnly(new[]
    {
        Alerts,
        Events,
        StateChanges,
        Maintenance,
        Tasks,
    });

    public TimelineSourceSummary(
        string name,
        string status,
        int returned,
        int? total = null,
        DateTime? coveredFrom = null,
        DateTime? coveredTo = null,
        DateTime? readAt = null,
        string? reason = null)
    {
        Name = name;
        Status = status;
        Returned = returned;
        Total = total;
        CoveredFrom = coveredFrom;
        CoveredTo = coveredTo;
        ReadAt = readAt;
        Reason = reason;
    }

    /// <summary>The source's name, one of <see cref="AllSources"/>.</summary>
    public string Name { get; }

    /// <summary>
    /// <see cref="Complete"/>, <see cref="CutShort"/>, <see cref="None"/>, <see cref="Failed"/> or
    /// <see cref="TimedOut"/>.
    /// </summary>
    public string Status { get; }

    /// <summary>How many of the source's entries are in the result.</summary>
    public int Returned { get; }

    /// <summary>How many entries the source matched in the window, or null when that is not known.</summary>
    public int? Total { get; }

    /// <summary>
    /// For a cut-short source, the earliest returned time, UTC; null otherwise, or when the event
    /// scan reached its cap.
    /// </summary>
    public DateTime? CoveredFrom { get; }

    /// <summary>
    /// For a cut-short source, the latest returned time, UTC; null otherwise, or when the event
    /// scan reached its cap.
    /// </summary>
    public DateTime? CoveredTo { get; }

    /// <summary>When the source's data was read from SCOM, UTC, or null when the read did not finish.</summary>
    public DateTime? ReadAt { get; }

    /// <summary>Why the source was cut short, failed or timed out, or null otherwise. A failure's message is SCOM text, returned as data.</summary>
    public string? Reason { get; }
}
