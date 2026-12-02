using System;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.ManagementPacks;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementPacks;

/// <summary>Read visible management packs and their saved pages for one management group connection.</summary>
public interface IManagementPackOperations : IOperations
{
    ManagementPackPage Find(string query, int limit, long startedTimestamp, CancellationToken cancellationToken);
    ManagementPackPage ContinuePage(Guid cursor, string query, int limit, CancellationToken cancellationToken);
}
