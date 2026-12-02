namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>The counts behind a performance counter list.</summary>
public sealed class PerformanceCounterTotals
{
    public PerformanceCounterTotals(int objectsRead, int seriesRead, int seriesMatched, int returned)
    {
        ObjectsRead = objectsRead;
        SeriesRead = seriesRead;
        SeriesMatched = seriesMatched;
        Returned = returned;
    }

    /// <summary>The objects in the set.</summary>
    public int ObjectsRead { get; }

    /// <summary>The rows the series read returned.</summary>
    public int SeriesRead { get; }

    /// <summary>The rows that passed <c>nameFilter</c>; every row read when the call gave none.</summary>
    public int SeriesMatched { get; }

    /// <summary>The rows returned, at most the call's <c>limit</c>.</summary>
    public int Returned { get; }
}
