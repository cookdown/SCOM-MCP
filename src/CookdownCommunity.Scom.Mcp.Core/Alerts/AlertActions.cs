using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// What an operator can do next about one alert (<c>scom_get_alert_actions</c>). The kinds that
/// apply only to a monitor's alert, and the kinds whose read failed, are null and left out.
/// </summary>
public sealed class AlertActions
{
    /// <summary>The <c>runWith</c> of a kind that this server has no tool for.</summary>
    public const string ConsoleRunWith = "console";

    /// <summary>The <c>runWith</c> of the update option: the server tool that updates an alert.</summary>
    public const string UpdateToolName = "scom_update_alert";

    public AlertActions(
        AlertActionsAlert alert,
        AlertUpdateOption update,
        AlertResetOption? reset = null,
        AlertRecalculateOption? recalculate = null,
        AlertDiagnosticList? diagnostics = null,
        AlertRecoveryList? recoveries = null,
        AlertTaskList? tasks = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        Alert = alert;
        Update = update;
        Reset = reset;
        Recalculate = recalculate;
        Diagnostics = diagnostics;
        Recoveries = recoveries;
        Tasks = tasks;
        Unavailable = unavailable;
    }

    /// <summary>The alert, in story 005's shapes.</summary>
    public AlertActionsAlert Alert { get; }

    /// <summary>The update option, always present.</summary>
    public AlertUpdateOption Update { get; }

    /// <summary>Reset Health, for a monitor's alert; null otherwise, or when a read it needs failed.</summary>
    public AlertResetOption? Reset { get; }

    /// <summary>Recalculate Health, for a monitor's alert; null otherwise, or when a read it needs failed.</summary>
    public AlertRecalculateOption? Recalculate { get; }

    /// <summary>The monitor's diagnostics, for a monitor's alert; null otherwise, or when a read it needs failed.</summary>
    public AlertDiagnosticList? Diagnostics { get; }

    /// <summary>The monitor's recoveries, for a monitor's alert; null otherwise, or when a read it needs failed.</summary>
    public AlertRecoveryList? Recoveries { get; }

    /// <summary>The tasks for the alert's object; null when the object or the task read failed.</summary>
    public AlertTaskList? Tasks { get; }

    /// <summary>The parts SCOM could not read, or null when every part was read.</summary>
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
