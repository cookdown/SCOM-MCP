namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The text limits of <c>scom_update_alert</c>. Each is SCOM's limit, not product policy, and this
/// is its one definition (spec FR-002). Lengths are counted in UTF-16 code units, as SCOM counts
/// them (research R4).
/// </summary>
/// <remarks>
/// Each number also appears as literal text in <c>scom_update_alert</c>'s parameter descriptions
/// in <c>AlertTools.cs</c>, because attribute text must be a compile-time string (plan, Complexity
/// Tracking). The two must be kept equal.
/// </remarks>
public static class AlertUpdateLimits
{
    /// <summary>
    /// The most characters of a comment. SCOM's limit, not product policy, and the one definition
    /// (spec FR-002): 2,001 made <c>Update</c> throw before sending. The number also appears as
    /// literal text in <c>scom_update_alert</c>'s <c>comment</c> parameter description in
    /// <c>AlertTools.cs</c>; keep the two equal.
    /// </summary>
    public const int CommentMaxLength = 2000;

    /// <summary>
    /// The most characters of an owner. SCOM's limit, not product policy, and the one definition
    /// (spec FR-002). The number also appears as literal text in <c>scom_update_alert</c>'s
    /// <c>owner</c> parameter description in <c>AlertTools.cs</c>; keep the two equal.
    /// </summary>
    public const int OwnerMaxLength = 255;

    /// <summary>
    /// The most characters of a ticket ID. SCOM's limit, not product policy, and the one definition
    /// (spec FR-002). The number also appears as literal text in <c>scom_update_alert</c>'s
    /// <c>ticketId</c> parameter description in <c>AlertTools.cs</c>; keep the two equal.
    /// </summary>
    public const int TicketIdMaxLength = 150;

    /// <summary>
    /// The most characters of each of custom fields 1 to 10. SCOM's limit, not product policy, and
    /// the one definition (spec FR-002). The number also appears as literal text in
    /// <c>scom_update_alert</c>'s <c>customField1</c> to <c>customField10</c> parameter
    /// descriptions in <c>AlertTools.cs</c>; keep them equal.
    /// </summary>
    public const int CustomFieldMaxLength = 255;
}
