using System;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>One retained health change of a monitor on an object, in the console's words.</summary>
public sealed class HealthChange
{
    public HealthChange(DateTime timeGenerated, string oldState, string newState)
    {
        TimeGenerated = timeGenerated;
        OldState = oldState;
        NewState = newState;
    }

    /// <summary>When the change happened, UTC.</summary>
    public DateTime TimeGenerated { get; }

    /// <summary>The state before the change.</summary>
    public string OldState { get; }

    /// <summary>The state after the change.</summary>
    public string NewState { get; }
}
