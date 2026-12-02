using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>The <c>bucket</c> values of <c>scom_get_performance_data</c>, and the standard sizes in order.</summary>
public static class PerformanceBucket
{
    /// <summary>The <c>bucket</c> value that picks the size from the collection interval, the default.</summary>
    public const string Auto = "auto";

    /// <summary>The five-minute bucket.</summary>
    public const string FiveMinutes = "5m";

    /// <summary>The fifteen-minute bucket.</summary>
    public const string FifteenMinutes = "15m";

    /// <summary>The one-hour bucket.</summary>
    public const string OneHour = "1h";

    /// <summary>The one-day bucket.</summary>
    public const string OneDay = "1d";

    /// <summary>
    /// The four standard sizes with their lengths, smallest first: <see cref="FiveMinutes"/>,
    /// <see cref="FifteenMinutes"/>, <see cref="OneHour"/> and <see cref="OneDay"/>.
    /// </summary>
    public static IReadOnlyList<KeyValuePair<string, TimeSpan>> Sizes { get; } = Array.AsReadOnly(new[]
    {
        new KeyValuePair<string, TimeSpan>(FiveMinutes, TimeSpan.FromMinutes(5)),
        new KeyValuePair<string, TimeSpan>(FifteenMinutes, TimeSpan.FromMinutes(15)),
        new KeyValuePair<string, TimeSpan>(OneHour, TimeSpan.FromHours(1)),
        new KeyValuePair<string, TimeSpan>(OneDay, TimeSpan.FromDays(1)),
    });
}
