namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>The <c>scope</c> values of <c>scom_list_performance_counters</c>.</summary>
public static class PerformanceCounterScope
{
    /// <summary>The <c>scope</c> value that reads the requested object alone, the default.</summary>
    public const string Object = "object";

    /// <summary>The <c>scope</c> value that reads the object's computer and that computer's containment subtree.</summary>
    public const string Computer = "computer";
}
