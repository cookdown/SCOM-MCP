using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>
/// An object's health now, in the console's words: <c>Healthy</c>, <c>Warning</c>,
/// <c>Critical</c> or <c>Not monitored</c>, or SCOM's number as text for any other value.
/// </summary>
public sealed class ObjectHealth
{
    public ObjectHealth(string state, DateTime? stateLastModified = null, IReadOnlyList<AggregateState>? aggregates = null)
    {
        State = state;
        StateLastModified = stateLastModified;
        Aggregates = aggregates;
    }

    /// <summary>The object's rolled-up health.</summary>
    public string State { get; }

    /// <summary>When the object's health last changed, UTC, or null when SCOM has never recorded a change.</summary>
    public DateTime? StateLastModified { get; }

    /// <summary>The top monitor's direct children, ordered by name, or null when they could not be read.</summary>
    public IReadOnlyList<AggregateState>? Aggregates { get; }
}
