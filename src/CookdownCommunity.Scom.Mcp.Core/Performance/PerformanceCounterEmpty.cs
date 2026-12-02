namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>Why a <c>scope: object</c> result has no rows.</summary>
public sealed class PerformanceCounterEmpty
{
    public PerformanceCounterEmpty(string note, int? performanceRulesTargeting = null)
    {
        Note = note;
        PerformanceRulesTargeting = performanceRulesTargeting;
    }

    /// <summary>Fixed text written by this server: what an empty result means, with a hint for a computer.</summary>
    public string Note { get; }

    /// <summary>The performance-collection rules that target the object's classes, or null when the rule read failed.</summary>
    public int? PerformanceRulesTargeting { get; }
}
