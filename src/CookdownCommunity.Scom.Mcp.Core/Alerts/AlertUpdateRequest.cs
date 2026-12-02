using System;
using System.Collections.Generic;
using System.Globalization;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// One <c>scom_update_alert</c> call, as the Host validated it. A plain carrier: the Host checks
/// every input against <see cref="AlertUpdateLimits"/> and the other rules before building it.
/// </summary>
/// <remarks>
/// A member that is null, a custom field that is not in <see cref="CustomFields"/> and a field not
/// in <see cref="Clear"/> are unchanged. The field names are the inputs' names, which the result's
/// <c>changed</c> and the <c>clear</c> input also use.
/// </remarks>
public sealed class AlertUpdateRequest
{
    /// <summary>The name of the resolution state field.</summary>
    public const string ResolutionStateField = "resolutionState";

    /// <summary>The name of the owner field.</summary>
    public const string OwnerField = "owner";

    /// <summary>The name of the ticket ID field.</summary>
    public const string TicketIdField = "ticketId";

    /// <summary>The name of the comment input.</summary>
    public const string CommentField = "comment";

    /// <summary>The name of the clear input.</summary>
    public const string ClearField = "clear";

    /// <summary>The lowest custom field number.</summary>
    public const int FirstCustomField = 1;

    /// <summary>The highest custom field number.</summary>
    public const int LastCustomField = 10;

    public AlertUpdateRequest(
        Guid alertId,
        IReadOnlyDictionary<int, string> customFields,
        IReadOnlyList<string> clear,
        bool confirmMonitorClose,
        string? comment = null,
        int? resolutionState = null,
        string? owner = null,
        string? ticketId = null)
    {
        AlertId = alertId;
        Comment = comment;
        ResolutionState = resolutionState;
        Owner = owner;
        TicketId = ticketId;
        CustomFields = customFields;
        Clear = clear;
        ConfirmMonitorClose = confirmMonitorClose;
    }

    /// <summary>
    /// The inputs <c>scom_update_alert</c> can change, in its input table's order: comment,
    /// resolutionState, owner, ticketId, customField1 to customField10, clear. It mirrors that
    /// tool's change inputs (every parameter but <c>alertId</c> and <c>confirmMonitorClose</c>), and
    /// story 011's quickstart step 2 checks it against them. <c>scom_get_alert_actions</c> returns it
    /// as <c>update.fields</c>.
    /// </summary>
    public static IReadOnlyList<string> ChangeInputs { get; } = BuildChangeInputs();

    /// <summary>The name of custom field <paramref name="number"/>, for example <c>customField1</c>.</summary>
    public static string CustomFieldName(int number) => "customField" + number.ToString(CultureInfo.InvariantCulture);

    private static IReadOnlyList<string> BuildChangeInputs()
    {
        var inputs = new List<string> { CommentField, ResolutionStateField, OwnerField, TicketIdField };
        for (var n = FirstCustomField; n <= LastCustomField; n++)
        {
            inputs.Add(CustomFieldName(n));
        }

        inputs.Add(ClearField);
        return inputs.AsReadOnly();
    }

    /// <summary>The alert to update.</summary>
    public Guid AlertId { get; }

    /// <summary>The comment to add to the alert's history, or null for none.</summary>
    public string? Comment { get; }

    /// <summary>The resolution state code to set, 0 to 255, or null to leave it unchanged.</summary>
    public int? ResolutionState { get; }

    /// <summary>The owner to set, or null when it is unchanged or cleared through <see cref="Clear"/>.</summary>
    public string? Owner { get; }

    /// <summary>The ticket ID to set, or null when it is unchanged or cleared through <see cref="Clear"/>.</summary>
    public string? TicketId { get; }

    /// <summary>The custom fields to set, by number from 1 to 10.</summary>
    public IReadOnlyDictionary<int, string> CustomFields { get; }

    /// <summary>
    /// The fields to empty: <see cref="OwnerField"/>, <see cref="TicketIdField"/> and the
    /// <see cref="CustomFieldName"/> names. None of them is also set.
    /// </summary>
    public IReadOnlyList<string> Clear { get; }

    /// <summary>Whether the user confirmed closing an alert raised by a monitor.</summary>
    public bool ConfirmMonitorClose { get; }
}
