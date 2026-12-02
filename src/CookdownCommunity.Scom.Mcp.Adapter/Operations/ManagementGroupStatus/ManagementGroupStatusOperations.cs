using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementGroupStatus;

internal sealed class ManagementGroupStatusOperations(ManagementGroupConnection connection)
    : BaseManagementGroupOperation(connection), IManagementGroupStatusOperations
{
    private const int BulkAgentLimit = 1500;
    private const string ManagementServersPart = "managementServers";
    private const string OpenAlertsPart = "openAlerts";
    private const string AgentsPart = "agents";

    private sealed class ServerRow(
        Guid computerId, string displayName, string principalName, string? version,
        Guid? healthServiceId, string? state, bool? isAvailable)
    {
        public Guid ComputerId { get; } = computerId;
        public string DisplayName { get; } = displayName;
        public string PrincipalName { get; } = principalName;
        public string? Version { get; } = version;
        public Guid? HealthServiceId { get; } = healthServiceId;
        public string? State { get; } = state;
        public bool? IsAvailable { get; } = isAvailable;
    }

    public Core.Objects.ManagementGroupStatus Read()
    {
        var group = Connection.Group;
        var unavailable = new List<UnavailablePart>();
        var servers = ReadServers(group, unavailable);
        ManagementAgentCounts? agents = null;
        try
        {
            agents = ReadAgents(group);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(AgentsPart, ex.Message));
        }

        return new Core.Objects.ManagementGroupStatus(servers, agents, unavailable.Count == 0 ? null : unavailable);
    }

    private static ManagementServerStatus[]? ReadServers(ManagementGroup group, List<UnavailablePart> unavailable)
    {
        ServerRow[] servers;
        try
        {
            servers = group.Administration.GetAllManagementServers()
                .Where(row => !row.IsGateway)
                .Select(row =>
                {
                    var service = row.HostedHealthService;
                    return new ServerRow(
                        row.Id, row.DisplayName ?? string.Empty, row.PrincipalName,
                        NullIfEmpty(row.Version?.ToString()), service?.Id,
                        service is null ? null : StateName(service.HealthState), service?.IsAvailable);
                })
                .OrderBy(row => row.DisplayName, StringComparer.OrdinalIgnoreCase)
                .ThenBy(row => row.ComputerId.ToString("D"), StringComparer.Ordinal)
                .ToArray();
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(ManagementServersPart, ex.Message));
            return null;
        }

        if (servers.Length == 0)
        {
            unavailable.Add(new UnavailablePart(ManagementServersPart, "No non-gateway management servers were returned."));
            return null;
        }

        var ids = servers.Where(server => server.HealthServiceId.HasValue)
            .Select(server => server.HealthServiceId!.Value)
            .Distinct()
            .ToArray();
        var watchers = ids.Length == 0 ? null : ReadWatchers(group, ids, unavailable);
        return servers.Select(server => new ManagementServerStatus(
            server.DisplayName, server.ComputerId, server.HealthServiceId, server.State, server.IsAvailable,
            server.Version, ReadServerAlerts(group, server, watchers, unavailable))).ToArray();
    }

    private static Dictionary<Guid, Guid>? ReadWatchers(
        ManagementGroup group, Guid[] healthServiceIds, List<UnavailablePart> unavailable)
    {
        try
        {
            var watcherClass = FindClass(group, "Microsoft.SystemCenter.HealthServiceWatcher");
            var predicate = string.Join(" OR ", healthServiceIds.Select(id => $"Name = '{id:D}'"));
            var reader = group.EntityObjects.GetObjectReader<PartialMonitoringObject>(
                new MonitoringObjectGenericCriteria(predicate), watcherClass, ObjectQueryOptions.Default);
            var watchers = new Dictionary<Guid, Guid>();
            foreach (var watcher in reader)
            {
                if (Guid.TryParse(watcher.Name, out var id))
                {
                    watchers.Add(id, watcher.Id);
                }
            }

            return watchers;
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(OpenAlertsPart, ex.Message));
            return null;
        }
    }

    private static ManagementServerAlertCounts? ReadServerAlerts(
        ManagementGroup group, ServerRow server, Dictionary<Guid, Guid>? watchers, List<UnavailablePart> unavailable)
    {
        if (server.HealthServiceId is not Guid serviceId)
        {
            unavailable.Add(new UnavailablePart(
                ManagementServersPart, "The management server has no hosted health service.", server.ComputerId));
            return null;
        }

        if (watchers is null)
        {
            return null;
        }

        if (!watchers.TryGetValue(serviceId, out var watcherId))
        {
            unavailable.Add(new UnavailablePart(OpenAlertsPart, "The health service watcher was not found.", server.ComputerId));
            return null;
        }

        try
        {
            var principalName = server.PrincipalName.Replace("'", "''");
            var scope = $"(PrincipalName = '{principalName}' OR MonitoringObjectId = '{watcherId:D}')";
            return new ManagementServerAlertCounts(
                CountOpenAlerts(group, scope, 2), CountOpenAlerts(group, scope, 1), CountOpenAlerts(group, scope, 0));
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(OpenAlertsPart, ex.Message, server.ComputerId));
            return null;
        }
    }

    private static int CountOpenAlerts(ManagementGroup group, string scope, int severity) =>
        AlertOperations.CountAlerts(group, AlertOperations.OpenAlertsCriteria + " AND " +
            AlertOperations.SeverityCriteria(severity) + " AND " + scope);

    private static ManagementAgentCounts ReadAgents(ManagementGroup group)
    {
        var agentClass = FindClass(group, "Microsoft.SystemCenter.Agent");
        var countOptions = new ObjectQueryOptions(ObjectPropertyRetrievalBehavior.None)
        {
            ObjectRetrievalMode = ObjectRetrievalOptions.Buffered,
            MaxResultCount = 1,
        };
        var total = group.EntityObjects.GetObjectReader<PartialMonitoringObject>(agentClass, countOptions).MaxCount;
        int available, notAvailable, success, warning, error, inMaintenance;
        if (total <= BulkAgentLimit)
        {
            available = notAvailable = success = warning = error = inMaintenance = 0;
            var rows = 0;
            foreach (var agent in group.EntityObjects.GetObjectReader<PartialMonitoringObject>(agentClass, ObjectQueryOptions.Default))
            {
                rows++;
                if (agent.IsAvailable) { available++; }
                else { notAvailable++; }
                if (agent.InMaintenanceMode) { inMaintenance++; }
                switch (agent.HealthState)
                {
                    case HealthState.Success: success++; break;
                    case HealthState.Warning: warning++; break;
                    case HealthState.Error: error++; break;
                }
            }

            if (rows != total)
            {
                throw new InvalidOperationException("The visible agent population changed between reads.");
            }

            // The SDK projects missing availability to true. The criteria evaluates the stored value.
            available -= CountAgents(group, agentClass, countOptions, "IsAvailable IS NULL");
        }
        else
        {
            available = CountAgents(group, agentClass, countOptions, "IsAvailable = 'True'");
            notAvailable = CountAgents(group, agentClass, countOptions, "IsAvailable = 'False'");
            success = CountAgents(group, agentClass, countOptions, "HealthState = 1");
            warning = CountAgents(group, agentClass, countOptions, "HealthState = 2");
            error = CountAgents(group, agentClass, countOptions, "HealthState = 3");
            inMaintenance = CountAgents(group, agentClass, countOptions, "InMaintenanceMode = 'True'");
        }

        var uninitialized = (long)total - success - warning - error;
        if (available < 0 || (long)available + notAvailable > total || uninitialized < 0 || inMaintenance > total)
        {
            throw new InvalidOperationException("The visible agent population changed between reads.");
        }

        return new ManagementAgentCounts(total, available, notAvailable, success, warning, error, (int)uninitialized, inMaintenance);
    }

    private static int CountAgents(ManagementGroup group, ManagementPackClass agentClass, ObjectQueryOptions options, string predicate) =>
        group.EntityObjects.GetObjectReader<PartialMonitoringObject>(
            new MonitoringObjectGenericCriteria(predicate), agentClass, options).MaxCount;

    private static ManagementPackClass FindClass(ManagementGroup group, string name) =>
        group.EntityTypes.GetClasses(new ManagementPackClassCriteria($"Name = '{name}'")).Single();

    private static string StateName(HealthState state) => state switch
    {
        HealthState.Success => nameof(HealthState.Success),
        HealthState.Warning => nameof(HealthState.Warning),
        HealthState.Error => nameof(HealthState.Error),
        HealthState.Uninitialized => nameof(HealthState.Uninitialized),
        _ => ((int)state).ToString(CultureInfo.InvariantCulture),
    };
}
