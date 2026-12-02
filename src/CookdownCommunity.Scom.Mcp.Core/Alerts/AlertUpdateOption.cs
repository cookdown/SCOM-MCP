using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The update option: the tool that updates an alert, and the inputs it can change.</summary>
public sealed class AlertUpdateOption
{
    public AlertUpdateOption(string runWith, IReadOnlyList<string> fields, string? consoleHint = null)
    {
        RunWith = runWith;
        Fields = fields;
        ConsoleHint = consoleHint;
    }

    /// <summary><see cref="AlertActions.UpdateToolName"/> or <see cref="AlertActions.ConsoleRunWith"/>.</summary>
    public string RunWith { get; }

    public string? ConsoleHint { get; }

    /// <summary><see cref="AlertUpdateRequest.ChangeInputs"/>.</summary>
    public IReadOnlyList<string> Fields { get; }
}
