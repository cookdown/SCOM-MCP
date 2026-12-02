namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The limits of <c>scom_get_performance_data</c> (story 013 spec FR-002, research R13). Each is the
/// owner's value (013-Q3) and product policy, not a verified technical limit, and this is its one
/// definition. The per-chunk sample cap reuses <see cref="PerformanceCounterLimits.MaximumSamplesRead"/>.
/// </summary>
public static class PerformanceDataLimits
{
    /// <summary>
    /// The window in hours when <c>from</c> or <c>to</c> is left out: 24. The owner's value (013-Q3),
    /// product policy, and the one definition (spec FR-002, plan Limits). The number is repeated as
    /// literal text in <c>scom_get_performance_data</c>'s <c>from</c> parameter description (plan,
    /// Complexity Tracking).
    /// </summary>
    public const int DefaultWindowHours = 24;

    /// <summary>
    /// The most points returned; a larger bucket is chosen when a size would give more: 200. The
    /// owner's value (013-Q3), product policy, and the one definition (spec FR-002, plan Limits). The
    /// number is repeated as literal text in <c>scom_get_performance_data</c>'s <c>bucket</c>
    /// parameter description and the no-bucket-fits error (plan, Complexity Tracking).
    /// </summary>
    public const int MaximumPoints = 200;

    /// <summary>
    /// The factor <c>auto</c> applies to the reference interval: the bucket is at least 3 times it.
    /// The owner's value (013-Q3), product policy, and the one definition (spec FR-002, plan Limits).
    /// </summary>
    public const int AutoFactor = 3;

    /// <summary>
    /// The hours one sample read covers: the window is read in chunks of at most 24 hours. The
    /// owner's value (013-Q3), product policy, and the one definition (spec FR-002, plan Limits).
    /// </summary>
    public const int ReadChunkHours = 24;

    /// <summary>
    /// The most gaps returned, longest first: 5. The owner's value (013-Q3), product policy, and the
    /// one definition (spec FR-002, plan Limits).
    /// </summary>
    public const int MaximumGaps = 5;

    /// <summary>
    /// The minutes before now within which <c>to</c> sets <c>mayStillArrive</c>: 15. The owner's value
    /// (013-Q3), product policy, and the one definition (spec FR-002, plan Limits).
    /// </summary>
    public const int LateDataMinutes = 15;

    /// <summary>
    /// The retention in days used only when SCOM's retention setting can't be read: 7. The owner's
    /// value (013-Q3), product policy, and the one definition (spec FR-002, plan Limits).
    /// </summary>
    public const int AssumedRetentionDays = 7;
}
