namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The limits of <c>scom_list_performance_counters</c> (story 012 spec FR-002, FR-004). Each is the
/// owner's value and product policy, not a verified technical limit, and this is its one definition.
/// </summary>
public static class PerformanceCounterLimits
{
    /// <summary>
    /// The most rows returned when <c>limit</c> is left out: 50. The owner's value, product policy,
    /// and the one definition (spec FR-002, plan Limits). The number is repeated as literal text in
    /// <c>scom_list_performance_counters</c>'s description and its <c>limit</c> parameter description
    /// (plan, Complexity Tracking).
    /// </summary>
    public const int DefaultLimit = 50;

    /// <summary>
    /// The largest <c>limit</c> a caller may pass: 200, from a smallest of 1. The owner's value,
    /// product policy, and the one definition (spec FR-002, plan Limits). The number is repeated as
    /// literal text in <c>scom_list_performance_counters</c>'s description and its <c>limit</c>
    /// parameter description (plan, Complexity Tracking).
    /// </summary>
    public const int MaximumLimit = 200;

    /// <summary>
    /// The most characters in <c>nameFilter</c>: 256, from a smallest of 1, as C32 validated. The
    /// owner's value, product policy, and the one definition (spec FR-002, plan Limits). The number
    /// is repeated as literal text in the <c>nameFilter</c> parameter description of
    /// <c>scom_list_performance_counters</c> (plan, Complexity Tracking).
    /// </summary>
    public const int MaximumNameFilterLength = 256;

    /// <summary>
    /// The most objects in a computer's set, with <c>objectsCut</c> set when the walk reached more:
    /// 200. The owner's value, product policy, and the one definition (spec FR-004, plan Limits). No
    /// input overrides it. The number is repeated as literal text in
    /// <c>scom_list_performance_counters</c>'s description (plan, Complexity Tracking).
    /// </summary>
    public const int MaximumObjects = 200;

    /// <summary>
    /// The freshness window in hours, ending at the call's time: 24. The owner's value, product
    /// policy, and the one definition (spec FR-004, plan Limits). No input overrides it. The number
    /// is repeated as literal text in <c>scom_list_performance_counters</c>'s description (plan,
    /// Complexity Tracking).
    /// </summary>
    public const int FreshnessHours = 24;

    /// <summary>
    /// The most rows the series read keeps, with <c>seriesCut</c> set when it stopped: 9,999. The
    /// owner's value, product policy, and the one definition (spec FR-004, plan Limits). No input
    /// overrides it, and no description repeats it. The cap plus one fits the SDK reader's largest
    /// batch of 10,000 rows, with one row left over to show a cut.
    /// </summary>
    public const int MaximumSeriesRead = 9999;

    /// <summary>
    /// The most samples one row's freshness read counts, with <c>samplesCut</c> set when it stopped:
    /// 9,999. The owner's value, product policy, and the one definition (spec FR-004, plan Limits).
    /// No input overrides it, and no description repeats it. The cap plus one fits the SDK reader's
    /// largest batch of 10,000 rows, with one row left over to show a cut.
    /// </summary>
    public const int MaximumSamplesRead = 9999;
}
