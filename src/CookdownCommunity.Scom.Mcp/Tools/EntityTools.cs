using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Core.Entities;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp.Tools;

/// <summary>
/// Topology tools: finding the monitored objects the other tools act on.
/// </summary>
/// <remarks>
/// This is the entry point to everything below the alert layer. A question about a server
/// arrives as a name, and SCOM works in object ids, so almost every session starts here.
/// </remarks>
[McpServerToolType]
public sealed class EntityTools
{
    private readonly EntityResolver _resolver;
    private readonly ILogger<EntityTools> _logger;

    public EntityTools(EntityResolver resolver, ILogger<EntityTools> logger)
    {
        _resolver = resolver;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_find_objects",
        Title = "Find SCOM monitored objects",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Find monitored objects — SCOM class instances — by name, health state, maintenance mode or " +
        "class. Use it to turn a server name into the object id that scom_get_health and " +
        "scom_get_state_changes take, and to answer questions about what is unhealthy. " +
        "One name usually belongs to several objects: a computer, its operating system, its disks and " +
        "its health service can all be called after the computer, which is why each result carries a " +
        "'fullName' naming its class. " +
        "To find what is wrong, filter with healthStates rather than reading everything: the filter is " +
        "applied by the management server, whereas the ordering of results is applied only to the page " +
        "that comes back. When 'truncated' is true the page is an arbitrary one, so narrow the search " +
        "rather than assuming the list is complete. " +
        "Results reflect the SCOM permissions of the user running this server, so an empty result may " +
        "mean 'not visible to you' rather than 'does not exist'.")]
    public async Task<EntityQueryResult> FindObjectsAsync(
        [Description("Match objects whose display name, internal name or path contains this text, e.g. 'SQL01' or 'contoso.com'.")]
        string? nameContains = null,
        [Description("Only objects in these health states. Success is healthy, Error is what the console calls Critical, and Uninitialized means no monitor has reported yet. Defaults to every state.")]
        EntityHealthState[]? healthStates = null,
        [Description("Filter on maintenance mode: true for only objects in maintenance, false to exclude them. Omit to ignore maintenance mode.")]
        bool? inMaintenanceMode = null,
        [Description("Only objects of this SCOM class, matched against the class's display name or internal name, e.g. 'Windows Computer' or 'Microsoft.SQLServer.Database'. Instances of classes derived from it are included. Omit to search every class.")]
        string? className = null,
        [Description("Maximum objects to return. Defaults to 50, capped at 500.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        var effectiveLimit = ResultLimits.Clamp(limit);

        _logger.LogDebug("Finding monitored objects matching {NameContains}.", nameContains);

        // The SCOM SDK is synchronous and every call is a round trip to the management server,
        // so this is offloaded for the same reason the alert tools are.
        return await Task.Run(
            () =>
            {
                var matches = _resolver.Find(
                    nameContains,
                    healthStates?.Select(state => (int)state).ToArray(),
                    inMaintenanceMode,
                    className,
                    effectiveLimit,
                    cancellationToken);

                return new EntityQueryResult
                {
                    Entities = matches.Objects.Select(EntityResolver.ToRecord).ToList(),
                    Count = matches.Objects.Count,
                    Truncated = matches.Truncated,
                    Classes = matches.Classes,
                    Criteria = matches.Criteria,
                };
            },
            cancellationToken).ConfigureAwait(false);
    }
}
