using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The result of an alert query, including whether it was cut short by the limit.</summary>
public sealed class AlertQueryResult
{
    /// <summary>Newest first.</summary>
    public IReadOnlyList<AlertRecord> Alerts { get; set; } = new List<AlertRecord>();

    public int Count { get; set; }

    /// <summary>Explicit, so a model narrows its filter rather than assuming it saw everything.</summary>
    public bool Truncated { get; set; }

    /// <summary>The expression executed, for debugging.</summary>
    public string Criteria { get; set; } = string.Empty;
}
