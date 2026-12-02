namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>
/// The shipped limits of <c>scom_get_timeline</c>. Each is the owner's value, product policy rather
/// than a verified technical limit, and this is its one definition.
/// </summary>
/// <remarks>
/// Each number also appears as literal text in <c>scom_get_timeline</c>'s description in
/// <c>TimelineTools.cs</c>. The two must be kept equal.
/// </remarks>
public static class TimelineLimits
{
    /// <summary>
    /// The window size in hours when <c>hours</c> is omitted. The owner's value, product policy, and
    /// the one definition (spec FR-003). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int DefaultHours = 24;

    /// <summary>
    /// The smallest window a caller may ask for, in hours. The owner's value, product policy, and
    /// the one definition (spec FR-003). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int MinimumHours = 1;

    /// <summary>
    /// The largest window a caller may ask for, in hours (7 days). The owner's value, product
    /// policy, and the one definition (spec FR-003). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int MaximumHours = 168;

    /// <summary>
    /// The most entries per source when <c>limit</c> is omitted. The owner's value, product policy,
    /// and the one definition (spec FR-006). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int DefaultLimit = 50;

    /// <summary>
    /// The largest <c>limit</c> a caller may ask for, in entries per source. The owner's value,
    /// product policy, and the one definition (spec FR-006). The number also appears as literal
    /// text in <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int MaximumLimit = 200;

    /// <summary>
    /// The most characters of an event message returned; a longer one is cut. The owner's value,
    /// product policy, and the one definition (spec FR-006). The number also appears as literal
    /// text in <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int MaximumMessageLength = 1000;

    /// <summary>
    /// The most events one events read scans before it stops. The owner's value, product policy,
    /// and the one definition (spec FR-006). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int EventScanCap = 2000;

    /// <summary>
    /// The most objects the object set covers, the target included. The owner's value, product
    /// policy, and the one definition (spec FR-006). The number also appears as literal text in
    /// <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int MaximumObjects = 500;

    /// <summary>
    /// The time each source's read may take, in seconds, before it is reported as <c>timedOut</c>.
    /// The owner's value, product policy, and the one definition (spec FR-007). The number also
    /// appears as literal text in <c>scom_get_timeline</c>'s description in <c>TimelineTools.cs</c>;
    /// keep the two equal.
    /// </summary>
    public const int SourceTimeLimitSeconds = 30;

    /// <summary>
    /// The most seconds a cached timeline read is served for (10 minutes, the constitution's maximum
    /// for state). The owner's value, product policy, and the one definition (spec FR-008). The
    /// number also appears as literal text in <c>scom_get_timeline</c>'s description in
    /// <c>TimelineTools.cs</c>; keep the two equal.
    /// </summary>
    public const int CacheSeconds = 600;
}
