using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    private const string Enabled = "enabled";
    private const string Disabled = "disabled";
    private const string Unknown = "unknown";
    private const string MonitoringLevel = "monitoringLevel";
    private const string Failed = "failed";
    private const string TimedOut = "timedOut";

    public EffectiveMonitoring? GetEffectiveMonitoring(Guid id, int limit)
    {
        var group = Connection.Group;
        PartialMonitoringObject item;
        try
        {
            item = group.EntityObjects.GetObject<PartialMonitoringObject>(id, ObjectQueryOptions.Default);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        var unavailable = new List<UnavailablePart>();
        WorkflowCandidate[]? rules = null;
        WorkflowCandidate[]? monitors = null;
        try
        {
            rules = group.Monitoring.GetRules(item, ManagementPackRuleCriteria.Empty)
                .Select(rule => new WorkflowCandidate(rule.Id, AlertWorkflow.RuleKind, null, rule.Name,
                    NullIfEmpty(rule.DisplayName), MonitoringPack(rule.GetManagementPack()), rule.Enabled.ToString(),
                    () => ReadEnabled(group.Overrides.GetResultantOverrides(item, rule).ResultantPropertyOverrides)))
                .OrderBy(rule => rule.Name, StringComparer.Ordinal).ToArray();
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Rules, ex.Message));
        }

        try
        {
            var monitorIds = new HashSet<Guid>();
            monitors = GetMonitorNodes(group.Monitoring.GetMonitorHierarchy(item))
                .Where(monitor => monitorIds.Add(monitor.Id))
                .Select(monitor => new WorkflowCandidate(monitor.Id, AlertWorkflow.MonitorKind,
                    MonitorKind(monitor) ?? throw new InvalidOperationException("SCOM returned an unknown monitor type."),
                    monitor.Name, NullIfEmpty(monitor.DisplayName), MonitoringPack(monitor.GetManagementPack()), monitor.Enabled.ToString(),
                    () => ReadEnabled(group.Overrides.GetResultantOverrides(item, monitor).ResultantPropertyOverrides)))
                .OrderBy(monitor => monitor.Name, StringComparer.Ordinal).ToArray();
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart("monitors", ex.Message));
        }

        var elapsed = Stopwatch.StartNew();
        HashSet<Guid>? referenced = null;
        try
        {
            referenced = ReadReferencedWorkflows(group.Overrides.GetOverrides());
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart("storedOverrides", ex.Message));
        }

        var budget = TimeSpan.FromSeconds(EffectiveMonitoringLimits.OverrideBudgetSeconds);
        var workflows = (rules ?? []).Concat(monitors ?? []);
        var rows = new List<EffectiveWorkflow>();
        var settingsEstablished = rules is not null && monitors is not null;
        foreach (var workflow in workflows)
        {
            if (referenced is not null && !referenced.Contains(workflow.Id) && Classify(workflow.DefaultValue) != Unknown)
            {
                rows.Add(workflow.ToRow(workflow.DefaultValue, null));
                continue;
            }

            if (elapsed.Elapsed >= budget)
            {
                rows.Add(workflow.ToRow(null, null, TimedOut, FormattableString.Invariant(
                    $"The {EffectiveMonitoringLimits.OverrideBudgetSeconds}-second override read budget elapsed before the resultant read started.")));
                settingsEstablished = false;
                continue;
            }

            try
            {
                var (value, winner) = workflow.ReadEnabled();
                rows.Add(ProjectResultantEnabled(workflow, value, winner));
            }
            catch (Exception ex)
            {
                rows.Add(workflow.ToRow(null, null, Failed, ex.Message));
                settingsEstablished = false;
            }
        }

        var displayed = rows
            .OrderBy(row => row.Override is not null ? 0 : row.Effective switch
            {
                Unknown => 1,
                Disabled => 2,
                _ => 3,
            })
            .ThenBy(row => row.DisplayName is null)
            .ThenBy(row => row.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(row => row.Name, StringComparer.Ordinal)
            .ThenBy(row => row.Id.ToString("D"), StringComparer.Ordinal)
            .Take(limit).ToArray();

        return new EffectiveMonitoring(
            new ObjectRef(item.Id, item.DisplayName ?? string.Empty),
            new EffectiveMonitoringCounts(rows.Count, rules?.Length, monitors?.Length,
                rows.Count(row => row.Effective == Enabled),
                rows.Count(row => row.Effective == Disabled),
                rows.Count(row => row.Effective == Unknown),
                rows.Count(row => row.Override is not null),
                displayed.Length),
            settingsEstablished, displayed.Length < rows.Count, displayed,
            unavailable.Count == 0 ? null : unavailable);
    }

    private static IEnumerable<ManagementPackMonitor> GetMonitorNodes(HierarchyNode<ManagementPackMonitor>? node)
    {
        if (node is null)
        {
            yield break;
        }

        if (node.Item is not null)
        {
            yield return node.Item;
        }

        foreach (var child in node.ChildNodes ?? Enumerable.Empty<HierarchyNode<ManagementPackMonitor>>())
        {
            foreach (var monitor in GetMonitorNodes(child))
            {
                yield return monitor;
            }
        }
    }

    private static HashSet<Guid> ReadReferencedWorkflows(IEnumerable<ManagementPackOverride> overrides)
    {
        var referenced = new HashSet<Guid>();
        foreach (var entry in overrides)
        {
            switch (entry)
            {
                case ManagementPackRulePropertyOverride ruleProperty:
                    referenced.Add(ruleProperty.Rule.Id);
                    break;
                case ManagementPackRuleConfigurationOverride ruleConfiguration:
                    referenced.Add(ruleConfiguration.Rule.Id);
                    break;
                case ManagementPackMonitorPropertyOverride monitorProperty:
                    referenced.Add(monitorProperty.Monitor.Id);
                    break;
                case ManagementPackMonitorConfigurationOverride monitorConfiguration:
                    referenced.Add(monitorConfiguration.Monitor.Id);
                    break;
            }
        }

        return referenced;
    }

    private static (string? Value, ManagementPackOverride? Winner) ReadEnabled<TProperty, TOverride>(
        IEnumerable<KeyValuePair<TProperty, ResultantOverride<TOverride>>> properties)
        where TProperty : struct
        where TOverride : ManagementPackOverride
    {
        foreach (var property in properties)
        {
            if (property.Key.ToString() == "Enabled")
            {
                return (property.Value.EffectiveValue, property.Value.EffectiveOverride);
            }
        }

        return (null, null);
    }

    private static EffectiveWorkflow ProjectResultantEnabled(
        WorkflowCandidate workflow, string? value, ManagementPackOverride? winner)
    {
        var projectedOverride = winner is null ? null
            : new EffectiveMonitoringOverride(winner.Id, winner.Name, MonitoringPack(winner.GetManagementPack()));
        return workflow.ToRow(value ?? workflow.DefaultValue, projectedOverride);
    }

    private static ManagementPackRef MonitoringPack(ManagementPack pack) => new(pack.Name, pack.Sealed);

    private static string Classify(string? value)
    {
        if (string.Equals(value, "true", StringComparison.OrdinalIgnoreCase))
        {
            return Enabled;
        }

        return string.Equals(value, "false", StringComparison.OrdinalIgnoreCase) ? Disabled : Unknown;
    }

    private sealed class WorkflowCandidate(
        Guid id, string kind, string? monitorType, string name, string? displayName, ManagementPackRef pack,
        string defaultValue, Func<(string? Value, ManagementPackOverride? Winner)> readEnabled)
    {
        internal Guid Id { get; } = id;
        internal string Name { get; } = name;
        internal string DefaultValue { get; } = defaultValue;
        internal Func<(string? Value, ManagementPackOverride? Winner)> ReadEnabled { get; } = readEnabled;

        internal EffectiveWorkflow ToRow(
            string? effectiveValue, EffectiveMonitoringOverride? winner, string? unknownReason = null, string? reason = null)
        {
            var effective = Classify(effectiveValue);
            return new EffectiveWorkflow(Id, kind, monitorType, Name, displayName, pack, effective, DefaultValue,
                effectiveValue, winner, unknownReason ?? (effective == Unknown ? MonitoringLevel : null), reason);
        }
    }
}
