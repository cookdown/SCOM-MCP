using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The alert an actions result is about, in story 005's types.</summary>
public sealed class AlertActionsAlert
{
    public AlertActionsAlert(Guid id, string name, ResolutionStateRef resolutionState, AlertWorkflow raisedBy, AlertSource source)
    {
        Id = id;
        Name = name;
        ResolutionState = resolutionState;
        RaisedBy = raisedBy;
        Source = source;
    }

    /// <summary>The alert's ID.</summary>
    public Guid Id { get; }

    /// <summary>The alert's name, text from SCOM returned as data.</summary>
    public string Name { get; }

    /// <summary>The alert's resolution state, named from the catalogue.</summary>
    public ResolutionStateRef ResolutionState { get; }

    /// <summary>The monitor or rule that raised the alert.</summary>
    public AlertWorkflow RaisedBy { get; }

    /// <summary>The object the alert was raised on.</summary>
    public AlertSource Source { get; }
}
