using System.Collections.Generic;
using AlertDetails = CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The outcome of one alert update: one class, not a hierarchy. <see cref="Kind"/> says which
/// outcome it is, and only that kind's members are set. Built through the static factory methods.
/// </summary>
public sealed class AlertUpdateOutcome
{
    /// <summary>The update ran, or nothing differed; the alert was read back.</summary>
    public const string UpdatedKind = "updated";

    /// <summary>The call would close an alert raised by a monitor without confirmation; nothing was written.</summary>
    public const string ConfirmationNeededKind = "confirmationNeeded";

    /// <summary>SCOM has no alert with the ID.</summary>
    public const string NotFoundKind = "notFound";

    /// <summary>The update was refused, by this server's check or by SCOM; <see cref="Message"/> says why.</summary>
    public const string RefusedKind = "refused";

    private AlertUpdateOutcome(
        string kind,
        UpdatedAlert? alert = null,
        IReadOnlyList<string>? changed = null,
        AlertDetails.AlertHistoryEntry? historyEntry = null,
        MonitorCloseConfirmation? confirmation = null,
        string? message = null)
    {
        Kind = kind;
        Alert = alert;
        Changed = changed;
        HistoryEntry = historyEntry;
        Confirmation = confirmation;
        Message = message;
    }

    /// <summary>
    /// The alert as read back, the fields this call changed in the input table's order (empty when
    /// every value already matched), and the history row the call wrote, or null when it wrote none.
    /// </summary>
    public static AlertUpdateOutcome Updated(UpdatedAlert alert, IReadOnlyList<string> changed, AlertDetails.AlertHistoryEntry? historyEntry = null) =>
        new AlertUpdateOutcome(UpdatedKind, alert: alert, changed: changed, historyEntry: historyEntry);

    /// <summary>The monitor-close question; nothing was written.</summary>
    public static AlertUpdateOutcome ConfirmationNeeded(MonitorCloseConfirmation confirmation) =>
        new AlertUpdateOutcome(ConfirmationNeededKind, confirmation: confirmation);

    /// <summary>SCOM has no alert with the ID.</summary>
    public static AlertUpdateOutcome NotFound() => new AlertUpdateOutcome(NotFoundKind);

    /// <summary>
    /// The update was refused, with the error text the tool returns: the unknown resolution state,
    /// several alerts for one ID, or a refusal from SCOM (contract, Errors).
    /// </summary>
    public static AlertUpdateOutcome Refused(string message) => new AlertUpdateOutcome(RefusedKind, message: message);

    /// <summary>One of the kind constants on this type.</summary>
    public string Kind { get; }

    /// <summary>The alert as read back; set for <see cref="UpdatedKind"/> only.</summary>
    public UpdatedAlert? Alert { get; }

    /// <summary>The fields this call changed; set for <see cref="UpdatedKind"/> only.</summary>
    public IReadOnlyList<string>? Changed { get; }

    /// <summary>The history row this call wrote; for <see cref="UpdatedKind"/> only, and null when it wrote none.</summary>
    public AlertDetails.AlertHistoryEntry? HistoryEntry { get; }

    /// <summary>The monitor-close question; set for <see cref="ConfirmationNeededKind"/> only.</summary>
    public MonitorCloseConfirmation? Confirmation { get; }

    /// <summary>The error text; set for <see cref="RefusedKind"/> only.</summary>
    public string? Message { get; }
}
