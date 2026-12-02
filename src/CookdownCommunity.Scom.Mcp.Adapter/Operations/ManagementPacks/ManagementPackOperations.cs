using System;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.ManagementPacks;
using CookdownCommunity.Scom.Mcp.Core.Workflows;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementPacks;

internal sealed class ManagementPackOperations : BaseManagementGroupOperation, IManagementPackOperations
{
    private static readonly StringComparer NameComparer = StringComparer.OrdinalIgnoreCase;

    private readonly SavedManagementPackQueries _saved = new();

    internal ManagementPackOperations(ManagementGroupConnection connection) : base(connection) { }

    public ManagementPackPage Find(string query, int limit, long startedTimestamp, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var generation = _saved.Generation;
        var rows = Connection.Group.ManagementPacks.GetManagementPacks()
            .Select(pack =>
            {
                cancellationToken.ThrowIfCancellationRequested();
                var displayName = pack.DisplayName;
                return (pack.Id, Pack: new WorkflowPackRef(pack.Name, pack.Version.ToString(), pack.Sealed,
                    string.IsNullOrEmpty(displayName) ? null : displayName));
            }).ToArray();

        var match = "all";
        if (Guid.TryParse(query, out var id))
        {
            rows = rows.Where(row => row.Id == id).ToArray();
            match = "id";
        }
        else if (query.Length > 0)
        {
            var exact = rows.Where(row => NameComparer.Equals(row.Pack.Name, query) ||
                NameComparer.Equals(row.Pack.DisplayName, query)).ToArray();
            if (exact.Length > 0)
            {
                rows = exact;
                match = "exact";
            }
            else
            {
                rows = rows.Where(row => Contains(row.Pack.Name, query) ||
                    Contains(row.Pack.DisplayName, query)).ToArray();
                match = "contains";
            }
        }

        var ordered = rows.OrderBy(row => row.Pack.DisplayName is null)
            .ThenBy(row => row.Pack.DisplayName, NameComparer)
            .ThenBy(row => row.Pack.Name, NameComparer)
            .ThenBy(row => row.Id.ToString("D"), StringComparer.Ordinal)
            .Select(row => row.Pack).ToArray();
        // A query that outlives a reconnect fails here: retiring this connection cleared its saved
        // queries and moved their generation, so Publish refuses the rows as unavailable and nothing
        // reaches the restored connection (story 028, FR-007).
        cancellationToken.ThrowIfCancellationRequested();
        return _saved.Publish(generation, query, match, ordered, limit, startedTimestamp);
    }

    public ManagementPackPage ContinuePage(Guid cursor, string query, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return _saved.Resume(cursor, query, limit);
    }

    public override void ClearCache()
    {
        _saved.Clear();
        base.ClearCache();
    }

    private static bool Contains(string? value, string query) =>
        value is not null && value.IndexOf(query, StringComparison.OrdinalIgnoreCase) >= 0;
}
