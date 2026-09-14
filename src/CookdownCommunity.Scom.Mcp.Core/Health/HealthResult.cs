using System.Collections.Generic;
using System.ComponentModel;
using CookdownCommunity.Scom.Mcp.Core.Entities;

namespace CookdownCommunity.Scom.Mcp.Core.Health;

/// <summary>An object's health tree, flattened depth-first.</summary>
/// <remarks>
/// Flattened rather than nested: <see cref="HealthNode.Depth"/> carries the shape, and a flat
/// list survives a limit cleanly where a truncated tree would leave orphaned branches.
/// </remarks>
public sealed class HealthResult
{
    [Description("The object whose health this is.")]
    public EntityRecord Entity { get; set; } = new EntityRecord();

    [Description("Monitors in the health tree, depth-first from the object's overall state downwards, so a parent always precedes its children.")]
    public IReadOnlyList<HealthNode> Nodes { get; set; } = new List<HealthNode>();

    [Description("How many monitors are in this result.")]
    public int Count { get; set; }

    [Description("True when the limit cut the tree short.")]
    public bool Truncated { get; set; }

    [Description("False when healthy monitors were filtered out, which is the default — the result then shows only what is wrong, and a healthy object returns no nodes at all.")]
    public bool IncludesHealthy { get; set; }

    [Description("Set when SCOM holds no state data for the object, which usually means nothing monitors it yet rather than that it is healthy.")]
    public string? Note { get; set; }
}
