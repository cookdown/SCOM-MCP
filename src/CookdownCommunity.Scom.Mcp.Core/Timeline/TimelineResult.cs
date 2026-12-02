using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>
/// What happened to one alert's or object's object set over a window, newest first.
/// </summary>
/// <remarks>
/// Names, messages, comments and other text from SCOM are returned as data. Times are UTC with
/// <see cref="System.DateTime.Kind"/> <see cref="System.DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class TimelineResult
{
    public TimelineResult(
        TimelineTarget target,
        TimelineWindow window,
        IReadOnlyList<TimelineSourceSummary> sources,
        IReadOnlyList<TimelineEntry> entries)
    {
        Target = target;
        Window = window;
        Sources = sources;
        Entries = entries;
    }

    /// <summary>The object the timeline is about, and the set of objects it covers.</summary>
    public TimelineTarget Target { get; }

    /// <summary>The window the timeline covers.</summary>
    public TimelineWindow Window { get; }

    /// <summary>One summary per requested source, in <see cref="TimelineSourceSummary.AllSources"/> order.</summary>
    public IReadOnlyList<TimelineSourceSummary> Sources { get; }

    /// <summary>Every source's entries in one list, newest first.</summary>
    public IReadOnlyList<TimelineEntry> Entries { get; }
}
