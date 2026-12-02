namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>One direct child of an object's top monitor, normally an aggregate such as Availability.</summary>
public sealed class AggregateState
{
    public AggregateState(string name, string state, string? displayName = null)
    {
        Name = name;
        DisplayName = displayName;
        State = state;
    }

    /// <summary>The monitor's name, for example <c>System.Health.AvailabilityState</c>.</summary>
    public string Name { get; }

    /// <summary>The monitor's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The monitor's stored state on the object, in the console's words.</summary>
    public string State { get; }
}
