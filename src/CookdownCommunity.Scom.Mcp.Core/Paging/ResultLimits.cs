using System;

namespace CookdownCommunity.Scom.Mcp.Core.Paging;

/// <summary>
/// Caps on how much SCOM data may be returned in a single tool result.
/// </summary>
/// <remarks>
/// An unbounded result is a correctness bug, not a performance one: it exhausts the model's
/// context window and the answer is lost.
/// </remarks>
public static class ResultLimits
{
    public const int DefaultLimit = 50;

    public const int MaxLimit = 500;

    /// <summary>
    /// Samples are counted in the thousands, not the tens: one day of one counter on one
    /// server is already ~288 at SCOM's usual five-minute interval.
    /// </summary>
    public const int DefaultSampleLimit = 1000;

    /// <summary>Past a few thousand points the answer is a coarser resolution, not more rows.</summary>
    public const int MaxSampleLimit = 5000;

    public static int Clamp(int? requested) =>
        Clamp(requested, DefaultLimit, MaxLimit);

    public static int ClampSamples(int? requested) =>
        Clamp(requested, DefaultSampleLimit, MaxSampleLimit);

    private static int Clamp(int? requested, int defaultValue, int maximum)
    {
        if (requested is null)
        {
            return defaultValue;
        }

        return Math.Min(Math.Max(requested.Value, 1), maximum);
    }
}
