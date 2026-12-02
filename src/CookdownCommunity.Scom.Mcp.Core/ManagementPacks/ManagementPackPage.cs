using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Workflows;

namespace CookdownCommunity.Scom.Mcp.Core.ManagementPacks;

public sealed class ManagementPackPage
{
    public ManagementPackPage(string query, string match, int total, IReadOnlyList<WorkflowPackRef> packs, string? nextCursor)
    {
        Query = query;
        Match = match;
        Total = total;
        Packs = packs;
        NextCursor = nextCursor;
    }

    public string Query { get; }
    public string Match { get; }
    public int Total { get; }
    public IReadOnlyList<WorkflowPackRef> Packs { get; }
    public string? NextCursor { get; }
}

public static class ManagementPackLimits
{
    public const int MaximumQueryLength = 256;
    public const int MinimumPageSize = 1;
    public const int DefaultPageSize = 100;
    public const int MaximumPageSize = 200;
    public const int SavedResultMinutes = 5;
}
