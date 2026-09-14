using System;
using System.Collections.Generic;
using System.ComponentModel;
using CookdownCommunity.Scom.Mcp.Core.Entities;

namespace CookdownCommunity.Scom.Mcp.Core.Health;

/// <summary>State change history for one object, newest first.</summary>
public sealed class StateChangeQueryResult
{
    [Description("The object whose history this is.")]
    public EntityRecord Entity { get; set; } = new EntityRecord();

    [Description("State changes, newest first. A monitor appearing repeatedly within a short window is flapping.")]
    public IReadOnlyList<StateChangeRecord> StateChanges { get; set; } = new List<StateChangeRecord>();

    [Description("How many state changes are in this result.")]
    public int Count { get; set; }

    [Description("True when the limit cut the result short, or when more monitors matched than were examined.")]
    public bool Truncated { get; set; }

    [Description("The monitors whose history was read. State change history is fetched per monitor, so the set examined is bounded — this names which ones it covered.")]
    public IReadOnlyList<string> MonitorsExamined { get; set; } = new List<string>();

    [Description("Start of the window read (UTC).")]
    public DateTime FromUtc { get; set; }

    [Description("End of the window read (UTC).")]
    public DateTime ToUtc { get; set; }
}
