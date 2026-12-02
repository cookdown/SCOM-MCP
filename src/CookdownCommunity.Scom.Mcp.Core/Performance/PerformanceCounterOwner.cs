using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>One object in the set, with its returned rows.</summary>
/// <remarks>The display name is text from SCOM, returned as data.</remarks>
public sealed class PerformanceCounterOwner
{
    /// <summary>The <c>relation</c> of the requested object, also when it is the computer.</summary>
    public const string Requested = "requested";

    /// <summary>The <c>relation</c> of the computer, when it isn't the requested object.</summary>
    public const string Computer = "computer";

    /// <summary>The <c>relation</c> of every other object in a computer's set.</summary>
    public const string OnComputer = "onComputer";

    public PerformanceCounterOwner(
        Guid id,
        string displayName,
        string relation,
        IReadOnlyList<PerformanceCounter> counters,
        ObjectClassRef? @class = null)
    {
        Id = id;
        DisplayName = displayName;
        Class = @class;
        Relation = relation;
        Counters = counters;
    }

    /// <summary>The object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name, as the set read it.</summary>
    public string DisplayName { get; }

    /// <summary>The class its first returned row names, or null when the lookup failed.</summary>
    public ObjectClassRef? Class { get; }

    /// <summary><see cref="Requested"/>, <see cref="Computer"/> or <see cref="OnComputer"/>.</summary>
    public string Relation { get; }

    /// <summary>
    /// The object's returned rows, by object name, counter name, instance name (an empty one
    /// first), rule display name, then series ID, each ignoring case.
    /// </summary>
    public IReadOnlyList<PerformanceCounter> Counters { get; }
}
