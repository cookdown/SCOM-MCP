using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The diagnostics an alert offers, capped at the call's <c>limit</c>.</summary>
public sealed class AlertDiagnosticList
{
    public AlertDiagnosticList(string runWith, string consoleHint, bool truncated, int total, IReadOnlyList<AlertDiagnostic> items)
    {
        RunWith = runWith;
        ConsoleHint = consoleHint;
        Truncated = truncated;
        Total = total;
        Items = items;
    }

    /// <summary><see cref="AlertActions.ConsoleRunWith"/>.</summary>
    public string RunWith { get; }

    /// <summary>Fixed text written by this server: where in the console to run one.</summary>
    public string ConsoleHint { get; }

    /// <summary>True when <see cref="Total"/> exceeds the call's <c>limit</c>.</summary>
    public bool Truncated { get; }

    /// <summary>The rows left after the filters, before the cap.</summary>
    public int Total { get; }

    /// <summary>At most <c>limit</c> rows, by display name, or name when it is empty, ignoring case, then by name.</summary>
    public IReadOnlyList<AlertDiagnostic> Items { get; }
}
