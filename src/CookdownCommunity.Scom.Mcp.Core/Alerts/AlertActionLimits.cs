namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The limits of <c>scom_get_alert_actions</c> (story 011 spec FR-002, FR-004). Each is the owner's
/// value and product policy, not a verified technical limit, and this is its one definition.
/// </summary>
public static class AlertActionLimits
{
    /// <summary>
    /// The most rows in each of the task, diagnostic and recovery lists when <c>limit</c> is left
    /// out: 50. The owner's value, product policy, and the one definition (spec FR-002). The number
    /// is repeated as literal text in <c>scom_get_alert_actions</c>'s description and its
    /// <c>limit</c> parameter description (plan, Complexity Tracking).
    /// </summary>
    public const int DefaultLimit = 50;

    /// <summary>
    /// The largest <c>limit</c> a caller may pass: 200, from a smallest of 1. The owner's value,
    /// product policy, and the one definition (spec FR-002). The number is repeated as literal
    /// text in <c>scom_get_alert_actions</c>'s description and its <c>limit</c> parameter
    /// description (plan, Complexity Tracking).
    /// </summary>
    public const int MaximumLimit = 200;

    /// <summary>
    /// The most characters kept of a task's, diagnostic's or recovery's description: 1,000, with
    /// <c>descriptionCut</c> set on a description that was cut. The owner's value, product policy,
    /// and the one definition (spec FR-004). No input overrides it, and no description repeats it.
    /// </summary>
    public const int MaximumDescriptionLength = 1000;
}
