using System.Collections.Generic;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Entities;

/// <summary>The result of an entity search, including whether it was cut short by the limit.</summary>
public sealed class EntityQueryResult
{
    [Description("Matching objects, least healthy first so the interesting ones survive the limit.")]
    public IReadOnlyList<EntityRecord> Entities { get; set; } = new List<EntityRecord>();

    [Description("How many objects are in this result.")]
    public int Count { get; set; }

    [Description("True when the limit cut the result short. Narrow the search rather than treating the list as complete.")]
    public bool Truncated { get; set; }

    [Description("The classes the search was narrowed to, if any. Empty means every class was searched.")]
    public IReadOnlyList<string> Classes { get; set; } = new List<string>();

    [Description("The criteria expression executed, for debugging.")]
    public string Criteria { get; set; } = string.Empty;
}
