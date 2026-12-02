using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>The rule that collects a performance series.</summary>
/// <remarks>The display name is text from SCOM, returned as data.</remarks>
public sealed class PerformanceRuleRef
{
    public PerformanceRuleRef(Guid id, string? displayName = null)
    {
        Id = id;
        DisplayName = displayName;
    }

    /// <summary>The rule's ID.</summary>
    public Guid Id { get; }

    /// <summary>The rule's display name, or null when it is empty.</summary>
    public string? DisplayName { get; }
}
