namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>Recalculate Health on the monitor that raised an alert, on the alert's object.</summary>
public sealed class AlertRecalculateOption
{
    public AlertRecalculateOption(string runWith, string consoleHint, bool available)
    {
        RunWith = runWith;
        ConsoleHint = consoleHint;
        Available = available;
    }

    /// <summary><see cref="AlertActions.ConsoleRunWith"/>.</summary>
    public string RunWith { get; }

    /// <summary>Fixed text written by this server: where in the console to recalculate.</summary>
    public string ConsoleHint { get; }

    /// <summary>True for a unit monitor whose type declares on-demand detection, when a reset is available.</summary>
    public bool Available { get; }
}
