using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>Reset Health on the monitor that raised an alert, on the alert's object.</summary>
public sealed class AlertResetOption
{
    public AlertResetOption(
        string runWith,
        string consoleHint,
        AlertActionMonitor monitor,
        string currentState,
        bool available,
        bool autoResolve,
        DateTime? stateLastModified = null)
    {
        RunWith = runWith;
        ConsoleHint = consoleHint;
        Monitor = monitor;
        CurrentState = currentState;
        StateLastModified = stateLastModified;
        Available = available;
        AutoResolve = autoResolve;
    }

    /// <summary><see cref="AlertActions.ConsoleRunWith"/>.</summary>
    public string RunWith { get; }

    /// <summary>Fixed text written by this server: where in the console to reset.</summary>
    public string ConsoleHint { get; }

    /// <summary>The monitor.</summary>
    public AlertActionMonitor Monitor { get; }

    /// <summary>The monitor's stored state on the object in story 007's words; Not monitored when SCOM holds none.</summary>
    public string CurrentState { get; }

    /// <summary>When that state was last modified, UTC, or null when SCOM holds no stored state.</summary>
    public DateTime? StateLastModified { get; }

    /// <summary>True when SCOM holds a stored state for the monitor on the object and it isn't Not monitored.</summary>
    public bool Available { get; }

    /// <summary>The monitor's own auto-resolve setting from its pack, false when it has no alert settings. Overrides are not applied.</summary>
    public bool AutoResolve { get; }
}
