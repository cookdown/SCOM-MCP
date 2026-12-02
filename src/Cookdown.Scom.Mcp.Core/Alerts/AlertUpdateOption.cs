using System.Collections.Generic;

namespace Cookdown.Scom.Mcp.Core.Alerts;

/// <summary>The update option: the tool that updates an alert, and the inputs it can change.</summary>
public sealed class AlertUpdateOption
{
    public AlertUpdateOption(string runWith, IReadOnlyList<string> fields)
    {
        RunWith = runWith;
        Fields = fields;
    }

    /// <summary><see cref="AlertActions.UpdateToolName"/>.</summary>
    public string RunWith { get; }

    /// <summary><see cref="AlertUpdateRequest.ChangeInputs"/>.</summary>
    public IReadOnlyList<string> Fields { get; }
}
