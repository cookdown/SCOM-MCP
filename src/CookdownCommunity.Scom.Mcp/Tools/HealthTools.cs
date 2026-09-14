using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Core.Entities;
using CookdownCommunity.Scom.Mcp.Core.Health;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Time;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp.Tools;

/// <summary>
/// Health tools: why an object is in the state it is, and how it got there.
/// </summary>
/// <remarks>
/// An alert says something is wrong; health says what. SCOM rolls a monitored object's state
/// up a tree of monitors, and the useful answer is nearly always a leaf several levels down —
/// which is what the console's Health Explorer exists to find, and what these two tools do
/// without one.
/// </remarks>
[McpServerToolType]
public sealed class HealthTools
{
    /// <summary>
    /// State change history is fetched one monitor at a time, so an unbounded selection would
    /// be an unbounded number of round trips to the management server.
    /// </summary>
    private const int MaxMonitorsExamined = 20;

    private const int DefaultStateChangeHours = 24 * 7;

    private readonly EntityResolver _resolver;
    private readonly ILogger<HealthTools> _logger;

    public HealthTools(EntityResolver resolver, ILogger<HealthTools> logger)
    {
        _resolver = resolver;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_get_health",
        Title = "Get SCOM health tree",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Explain why a monitored object is unhealthy, by reading the tree of monitors beneath it — the " +
        "console's Health Explorer. An object's state is rolled up from its monitors, so the object " +
        "itself only says that something is wrong; the monitor that is actually failing is the answer, " +
        "and it is usually several levels down. " +
        "By default only unhealthy monitors are returned, and a healthy subtree is not descended into, " +
        "so a healthy object returns no nodes at all. Nodes come back depth-first with a 'depth' field, " +
        "so a parent always precedes the monitors that roll up into it. " +
        "Identify the object by id where possible; a name that matches several objects is reported as " +
        "ambiguous rather than guessed at, and the error lists the candidates.")]
    public async Task<HealthResult> GetHealthAsync(
        [Description("The object to explain, as an id from scom_find_objects, or a display name, path or FQDN.")]
        string entity,
        [Description("Include monitors that are healthy. Off by default, because on a real server they are the overwhelming majority and none of them is the answer.")]
        bool includeHealthy = false,
        [Description("How far down the tree to read. Defaults to 10 levels, which reaches the leaf monitors of every management pack in normal use.")]
        int? maxDepth = null,
        [Description("Maximum monitors to return. Defaults to 50, capped at 500.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        var effectiveLimit = ResultLimits.Clamp(limit);
        var effectiveDepth = maxDepth is > 0 ? Math.Min(maxDepth.Value, 50) : 10;

        return await Task.Run(
            () => ExecuteHealth(entity, includeHealthy, effectiveDepth, effectiveLimit, cancellationToken),
            cancellationToken).ConfigureAwait(false);
    }

    [McpServerTool(
        Name = "scom_get_state_changes",
        Title = "Get SCOM state change history",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Read the history of a monitored object's health transitions: which monitor changed, from what " +
        "state to what state, and when. Use it to tell a condition that broke once from one that is " +
        "flapping — the same monitor appearing repeatedly within a short window is flapping, which an " +
        "alert's repeat count hints at but does not date. " +
        "History is stored per monitor, so a selection has to be made: name a monitor with " +
        "monitorNameContains, or leave it out and the currently unhealthy monitors are read, which is " +
        "what answers 'how long has this been broken'. The monitors actually examined are named in the " +
        "result. A monitor that has since recovered will not be picked up automatically — name it to " +
        "see its history.")]
    public async Task<StateChangeQueryResult> GetStateChangesAsync(
        [Description("The object whose history to read, as an id from scom_find_objects, or a display name, path or FQDN.")]
        string entity,
        [Description("Only monitors whose name contains this text, e.g. 'Free Space'. Omit to read the monitors that are currently unhealthy.")]
        string? monitorNameContains = null,
        [Description("How many hours back to read. Defaults to 168, which is one week, and is capped at ten years.")]
        int? withinHours = null,
        [Description("Maximum state changes to return. Defaults to 50, capped at 500.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        var effectiveLimit = ResultLimits.Clamp(limit);
        var hours = LookbackWindow.ClampOrDefault(withinHours, DefaultStateChangeHours);

        return await Task.Run(
            () => ExecuteStateChanges(entity, monitorNameContains, hours, effectiveLimit, cancellationToken),
            cancellationToken).ConfigureAwait(false);
    }

    private HealthResult ExecuteHealth(
        string entity,
        bool includeHealthy,
        int maxDepth,
        int limit,
        CancellationToken cancellationToken)
    {
        var monitoringObject = _resolver.Resolve(entity, cancellationToken);
        var result = new HealthResult
        {
            Entity = EntityResolver.ToRecord(monitoringObject),
            IncludesHealthy = includeHealthy,
        };

        _logger.LogDebug("Reading the health tree for {Entity}.", result.Entity.DisplayName);

        HierarchyNode<MonitoringState>? root;

        try
        {
            root = monitoringObject.GetStateHierarchy();
        }
        catch (ObjectNotFoundException ex)
        {
            // Not an error: a discovered object with nothing targeting it has no state at all.
            _logger.LogDebug(ex, "No state data for {Entity}.", result.Entity.DisplayName);

            result.Note = "SCOM holds no state data for this object, which usually means no monitor " +
                          "targets it rather than that it is healthy.";
            return result;
        }

        var nodes = new List<HealthNode>();
        var truncated = !Collect(root, nodes, depth: 0, maxDepth, includeHealthy, limit, cancellationToken);

        result.Nodes = nodes;
        result.Count = nodes.Count;
        result.Truncated = truncated;

        return result;
    }

    /// <summary>
    /// Depth-first so a parent always precedes its children, which is what makes the flat list
    /// readable as a tree.
    /// </summary>
    /// <returns>False if the limit was hit and the walk stopped early.</returns>
    private static bool Collect(
        HierarchyNode<MonitoringState>? node,
        List<HealthNode> nodes,
        int depth,
        int maxDepth,
        bool includeHealthy,
        int limit,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();

        if (node?.Item is null || depth > maxDepth)
        {
            return true;
        }

        var state = node.Item;
        var healthState = (EntityHealthState)(int)state.HealthState;

        // A healthy monitor rolls up healthy children, so the whole subtree can be skipped
        // rather than walked and filtered. That is what keeps this to one useful page.
        if (!includeHealthy && healthState == EntityHealthState.Success)
        {
            return true;
        }

        if (nodes.Count >= limit)
        {
            return false;
        }

        nodes.Add(new HealthNode
        {
            MonitorDisplayName = SdkValues.Text(state.MonitorDisplayName) ?? SdkValues.Text(state.MonitorName) ?? "(unnamed monitor)",
            MonitorName = SdkValues.Text(state.MonitorName),
            MonitorId = state.MonitorId,
            HealthState = healthState,
            OperationalState = SdkValues.Text(state.OperationalState),
            LastModifiedUtc = SdkValues.AsUtc(state.LastTimeModified),
            Depth = depth,
            MonitorDescription = SdkValues.Text(state.MonitorDescription),
        });

        if (node.ChildNodes is null)
        {
            return true;
        }

        foreach (var child in node.ChildNodes)
        {
            if (!Collect(child, nodes, depth + 1, maxDepth, includeHealthy, limit, cancellationToken))
            {
                return false;
            }
        }

        return true;
    }

    private StateChangeQueryResult ExecuteStateChanges(
        string entity,
        string? monitorNameContains,
        int hours,
        int limit,
        CancellationToken cancellationToken)
    {
        var monitoringObject = _resolver.Resolve(entity, cancellationToken);
        var toUtc = DateTime.UtcNow;
        var fromUtc = toUtc.AddHours(-hours);

        var result = new StateChangeQueryResult
        {
            Entity = EntityResolver.ToRecord(monitoringObject),
            FromUtc = fromUtc,
            ToUtc = toUtc,
        };

        List<MonitoringState> states;

        try
        {
            states = Flatten(monitoringObject.GetStateHierarchy()).ToList();
        }
        catch (ObjectNotFoundException ex)
        {
            _logger.LogDebug(ex, "No state data for {Entity}.", result.Entity.DisplayName);
            return result;
        }

        var selected = Select(states, monitorNameContains).ToList();
        var examined = selected.Take(MaxMonitorsExamined).ToList();
        var changes = new List<StateChangeRecord>();

        foreach (var state in examined)
        {
            cancellationToken.ThrowIfCancellationRequested();

            var monitorName = SdkValues.Text(state.MonitorDisplayName) ?? SdkValues.Text(state.MonitorName) ?? "(unnamed monitor)";

            foreach (var change in StateChangeEvents(state))
            {
                var timeGenerated = SdkValues.AsUtc(change.TimeGenerated);

                if (timeGenerated < fromUtc || timeGenerated > toUtc)
                {
                    continue;
                }

                changes.Add(new StateChangeRecord
                {
                    MonitorDisplayName = monitorName,
                    MonitorId = state.MonitorId,
                    OldHealthState = (EntityHealthState)(int)change.OldHealthState,
                    NewHealthState = (EntityHealthState)(int)change.NewHealthState,
                    OldOperationalState = SdkValues.Text(change.OldOperationalState),
                    NewOperationalState = SdkValues.Text(change.NewOperationalState),
                    TimeGeneratedUtc = timeGenerated,
                });
            }
        }

        var ordered = changes.OrderByDescending(change => change.TimeGeneratedUtc).ToList();

        result.Truncated = ordered.Count > limit || selected.Count > examined.Count;
        result.StateChanges = ordered.Take(limit).ToList();
        result.Count = result.StateChanges.Count;
        result.MonitorsExamined = examined
            .Select(state => SdkValues.Text(state.MonitorDisplayName) ?? SdkValues.Text(state.MonitorName) ?? "(unnamed monitor)")
            .ToList();

        return result;
    }

    private IEnumerable<MonitoringStateChangeEvent> StateChangeEvents(MonitoringState state)
    {
        try
        {
            return state.GetStateChangeEvents();
        }
        catch (ObjectNotFoundException ex)
        {
            // A monitor that has never run has no state row, and so no history to read.
            _logger.LogDebug(ex, "No state change history for monitor {MonitorId}.", state.MonitorId);
            return Array.Empty<MonitoringStateChangeEvent>();
        }
    }

    /// <summary>
    /// Named monitors when the caller named one; otherwise the unhealthy ones, because "how
    /// long has this been broken" is the question the history is nearly always read to answer.
    /// </summary>
    private static IEnumerable<MonitoringState> Select(
        IEnumerable<MonitoringState> states,
        string? monitorNameContains)
    {
        if (string.IsNullOrWhiteSpace(monitorNameContains))
        {
            return states.Where(state => (EntityHealthState)(int)state.HealthState != EntityHealthState.Success);
        }

        var needle = monitorNameContains!.Trim();

        return states.Where(state =>
            Matches(state.MonitorDisplayName, needle) || Matches(state.MonitorName, needle));
    }

    private static bool Matches(string? value, string needle) =>
        value is not null
        && CultureInfo.InvariantCulture.CompareInfo.IndexOf(value, needle, CompareOptions.OrdinalIgnoreCase) >= 0;

    private static IEnumerable<MonitoringState> Flatten(HierarchyNode<MonitoringState>? node)
    {
        if (node?.Item is null)
        {
            yield break;
        }

        yield return node.Item;

        if (node.ChildNodes is null)
        {
            yield break;
        }

        foreach (var child in node.ChildNodes)
        {
            foreach (var descendant in Flatten(child))
            {
                yield return descendant;
            }
        }
    }
}
