using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>
/// <c>scom_get_alert_actions</c>'s three list reads (story 011 research R3, R6, R7): the object's
/// tasks without the hidden ones, and the monitor's diagnostics and recoveries, each in order,
/// capped at the call's limit, with each description cut. Failures propagate to the caller, which
/// lists the part as unavailable.
/// </summary>
internal static class AlertActionReads
{
    /// <summary>The enumeration that hides a task from the console's Tasks pane (research R3).</summary>
    internal const string HiddenCategoryName = "System.Library.HiddenElement";

    /// <summary>The <c>consoleHint</c> of <c>reset</c> (contract, Console hints).</summary>
    internal const string ResetHint = "In the Operations console, open Health Explorer on the alert's object, select this monitor and choose Reset Health. This server has no reset tool. A reset marks the monitor healthy and fixes nothing; the alert then closes by itself only when auto-resolve is on. The autoResolve value shown is the pack's setting, and an override can change it.";

    /// <summary>The <c>consoleHint</c> of <c>recalculate</c> (contract, Console hints).</summary>
    internal const string RecalculateHint = "In the Operations console, open Health Explorer on the alert's object, select this monitor and choose Recalculate Health. This server has no recalculate tool.";

    /// <summary>The <c>consoleHint</c> of <c>diagnostics</c> (contract, Console hints).</summary>
    private const string DiagnosticsHint = "In the Operations console, open Health Explorer on the alert's object, select a state change event of this monitor, and run the diagnostic from there.";
    private const string DiagnosticsToolHint = " For a standalone diagnostic with an applicable monitor state, preview it with scom_execute_action and ask the user to approve the exact preview. The tool refuses diagnostics with linked recoveries and requires full recovery definition visibility.";

    /// <summary>The <c>consoleHint</c> of <c>recoveries</c> (contract, Console hints).</summary>
    private const string RecoveriesHint = "In the Operations console, open Health Explorer on the alert's object, select a state change event of this monitor, and run the recovery from there. A chained recovery is offered after its diagnostic.";
    private const string RecoveriesToolHint = " For a plain recovery, preview it with scom_execute_action and ask the user to approve the exact preview. That tool excludes resetting and chained recoveries and actions without an execution state.";

    /// <summary>The <c>consoleHint</c> of <c>tasks</c> (contract, Console hints).</summary>
    private const string TasksHint = "In the Operations console, select the alert's object and run the task from the Tasks pane.";
    private const string TasksToolHint = " Preview the task with scom_execute_action and ask the user to approve the exact preview. The tool excludes hidden tasks.";

    /// <summary>
    /// The tasks SCOM applies to <paramref name="object"/>, base-class tasks included, without those
    /// in the hidden category. Disabled tasks are kept.
    /// </summary>
    internal static AlertTaskList Tasks(ManagementGroup group, PartialMonitoringObject @object, int limit, bool writes)
    {
        var rows = ReadTasks(group, @object, ManagementPackTaskCriteria.Empty)
            .Where(t => !IsHidden(t))
            .Select(t =>
            {
                var description = Cut(t.Description, out var cut);
                return new AlertTask(
                    t.Id,
                    t.Name,
                    ItemPackRef(t.GetManagementPack()),
                    TargetClass(group, t.Target),
                    t.Enabled,
                    t.Timeout,
                    displayName: NullIfEmpty(t.DisplayName),
                    description: description,
                    descriptionCut: cut);
            })
            .ToList();

        var items = Capped(rows, r => r.DisplayName, r => r.Name, limit);
        return new AlertTaskList(AlertActions.ConsoleRunWith, writes ? TasksHint + TasksToolHint : TasksHint, rows.Count > limit, rows.Count, items);
    }

    internal static IEnumerable<ManagementPackTask> ReadTasks(ManagementGroup group, PartialMonitoringObject target,
        ManagementPackTaskCriteria criteria) => group.TaskConfiguration.GetTasks(target, criteria);

    /// <summary>The diagnostics of monitor <paramref name="monitorId"/> on <paramref name="object"/>, filtered on the server.</summary>
    internal static AlertDiagnosticList Diagnostics(ManagementGroup group, PartialMonitoringObject @object, Guid monitorId, int limit, bool writes)
    {
        var rows = group.Monitoring.GetDiagnostics(@object, new ManagementPackDiagnosticCriteria(MonitorEquals(monitorId)))
            .Select(d =>
            {
                var description = Cut(d.Description, out var cut);
                return new AlertDiagnostic(
                    d.Id,
                    d.Name,
                    ItemPackRef(d.GetManagementPack()),
                    ObjectOperations.Words(d.ExecuteOnState),
                    IsEnabled(d.Enabled),
                    displayName: NullIfEmpty(d.DisplayName),
                    description: description,
                    descriptionCut: cut);
            })
            .ToList();

        var items = Capped(rows, r => r.DisplayName, r => r.Name, limit);
        return new AlertDiagnosticList(AlertActions.ConsoleRunWith, writes ? DiagnosticsHint + DiagnosticsToolHint : DiagnosticsHint, rows.Count > limit, rows.Count, items);
    }

    /// <summary>
    /// The recoveries of monitor <paramref name="monitorId"/> on <paramref name="object"/>, filtered
    /// on the server. A recovery chained to a diagnostic comes back in the same call.
    /// </summary>
    internal static AlertRecoveryList Recoveries(ManagementGroup group, PartialMonitoringObject @object, Guid monitorId, int limit, bool writes)
    {
        var rows = group.Monitoring.GetRecoveries(@object, new ManagementPackRecoveryCriteria(MonitorEquals(monitorId)))
            .Select(r =>
            {
                var description = Cut(r.Description, out var cut);
                return new AlertRecovery(
                    r.Id,
                    r.Name,
                    ItemPackRef(r.GetManagementPack()),
                    r.ResetMonitor,
                    IsEnabled(r.Enabled),
                    displayName: NullIfEmpty(r.DisplayName),
                    description: description,
                    descriptionCut: cut,
                    executeOnState: r.ExecuteOnState is HealthState state ? ObjectOperations.Words(state) : null,
                    afterDiagnostic: r.ExecuteOnDiagnostic?.Id);
            })
            .ToList();

        var items = Capped(rows, r => r.DisplayName, r => r.Name, limit);
        return new AlertRecoveryList(AlertActions.ConsoleRunWith, writes ? RecoveriesHint + RecoveriesToolHint : RecoveriesHint, rows.Count > limit, rows.Count, items);
    }

    /// <summary>
    /// True when one of the task's categories is the hidden-element enumeration. The reference's
    /// own <c>Name</c> is empty on these categories (lab, 2026-11-19): only its ID is set, so the
    /// enumeration is resolved with <c>GetElement()</c> and its name compared.
    /// </summary>
    internal static bool IsHidden(ManagementPackTask task) =>
        task.GetCategories().Any(c => string.Equals(EnumerationName(c), HiddenCategoryName, StringComparison.Ordinal));

    /// <summary>The name of a category's enumeration, or null when it has none or SCOM no longer finds it.</summary>
    private static string? EnumerationName(ManagementPackCategory category)
    {
        if (category.Value is null)
        {
            return null;
        }

        try
        {
            return category.Value.GetElement()?.Name;
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }
    }

    /// <summary>
    /// Research R6: the pack's own setting, true unless it says false, so any monitoring level
    /// counts as true. Overrides are not read.
    /// </summary>
    internal static bool IsEnabled(ManagementPackMonitoringLevel level) => level != ManagementPackMonitoringLevel.@false;

    /// <summary>An item's pack: its name and whether it is sealed (spec FR-003).</summary>
    private static ManagementPackRef ItemPackRef(ManagementPack pack) => new ManagementPackRef(pack.Name, pack.Sealed);

    /// <summary>The task's target class, with its display name; ID only when the class can't be read.</summary>
    private static AlertClassRef TargetClass(ManagementGroup group, ManagementPackElementReference<ManagementPackClass> target)
    {
        try
        {
            return new AlertClassRef(target.Id, displayName: NullIfEmpty(group.EntityTypes.GetClass(target.Id)?.DisplayName));
        }
        catch (Exception)
        {
            return new AlertClassRef(target.Id);
        }
    }

    /// <summary>
    /// The criteria text for the rows of one monitor. Only a typed GUID reaches it, formatted by
    /// the runtime, so no caller text enters the expression.
    /// </summary>
    private static string MonitorEquals(Guid monitorId) =>
        "Monitor = '" + monitorId.ToString("D", CultureInfo.InvariantCulture) + "'";

    /// <summary>
    /// Research R7: by display name, or name when the display name is empty, ignoring case, then by
    /// name, both ordinal; then the first <paramref name="limit"/> rows.
    /// </summary>
    private static IReadOnlyList<T> Capped<T>(List<T> rows, Func<T, string?> displayName, Func<T, string> name, int limit)
    {
        var array = rows
            .OrderBy(r => displayName(r) ?? name(r), StringComparer.OrdinalIgnoreCase)
            .ThenBy(name, StringComparer.Ordinal)
            .Take(limit)
            .ToArray();

        return new ReadOnlyCollection<T>(array);
    }

    /// <summary>
    /// Research R7: an empty description is left out; a longer one is cut at
    /// <see cref="AlertActionLimits.MaximumDescriptionLength"/>, one character shorter when the cut
    /// would split a surrogate pair, as story 008's <c>KnowledgeText.Cut</c> does.
    /// <paramref name="cut"/> is true when it was cut, null otherwise.
    /// </summary>
    private static string? Cut(string? text, out bool? cut)
    {
        cut = null;
        if (string.IsNullOrEmpty(text))
        {
            return null;
        }

        if (text!.Length <= AlertActionLimits.MaximumDescriptionLength)
        {
            return text;
        }

        var length = AlertActionLimits.MaximumDescriptionLength;
        if (char.IsHighSurrogate(text[length - 1]))
        {
            length--;
        }

        cut = true;
        return text.Substring(0, length);
    }
}
