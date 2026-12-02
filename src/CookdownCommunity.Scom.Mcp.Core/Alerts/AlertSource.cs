using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The object an alert was raised on, as stored on the alert, plus its class.
/// </summary>
/// <remarks>Names and paths are text from SCOM, returned as data.</remarks>
public sealed class AlertSource
{
    public AlertSource(Guid id, string displayName, AlertClassRef @class, string? path = null, string? computer = null)
    {
        Id = id;
        DisplayName = displayName;
        Path = path;
        Computer = computer;
        Class = @class;
    }

    /// <summary>The monitoring object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name as stored on the alert.</summary>
    public string DisplayName { get; }

    /// <summary>The object's path as stored on the alert, or null when SCOM has none.</summary>
    public string? Path { get; }

    /// <summary>
    /// The principal name of the computer hosting the object, as stored on the alert, or null
    /// when the object is hosted by no computer.
    /// </summary>
    public string? Computer { get; }

    /// <summary>The object's class.</summary>
    public AlertClassRef Class { get; }
}
