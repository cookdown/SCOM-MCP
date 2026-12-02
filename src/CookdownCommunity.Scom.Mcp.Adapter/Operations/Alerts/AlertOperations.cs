using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Workflows;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using AlertDetails = CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>
/// The alert operations area. It caches immutable Core values and plain monitor facts, never SDK
/// objects, so its entries are safe to share between callers: the resolution state catalogue, each
/// alert's monitor as <see cref="MonitorFacts"/>, and each unit monitor type's on-demand flag (story
/// 011 research R4). A failed read is not cached: the next call reads again. Monitor and monitor
/// type entries expire after <see cref="BaseManagementGroupOperation.ConfigurationCacheSeconds"/>.
/// Configuration entries are dropped by <c>ClearCache()</c> and by their expiry. Saved Find Alerts pages
/// belong to this connection, so a reconnect leaves them behind (story 028).
/// </summary>
internal sealed partial class AlertOperations : BaseManagementGroupOperation, IAlertOperations
{
    private const string ResolutionStatesKey = "ResolutionStates";

    private const string MonitorKeyPrefix = "Monitor:";

    private const string MonitorTypeKeyPrefix = "MonitorType:";

    /// <summary>The readers' largest <c>BufferSize</c> (prototype, Runtime).</summary>
    private const int MaximumRead = 10000;

    /// <summary>The resolution state code that closes an alert.</summary>
    private const int ClosedCode = 255;

    // Story 028: history rows returned with an alert read after an update whose outcome is unknown.
    private const int RecentHistoryRows = 5;

    /// <summary>The confirmation message's first sentence when the monitor's state is known; {0} is the state word.</summary>
    private const string MonitorStateKnownLead = "This alert was raised by a monitor that is currently {0}.";

    /// <summary>The confirmation message's first sentence when the monitor's state could not be read.</summary>
    private const string MonitorStateUnknownLead = "This alert was raised by a monitor whose current health could not be read.";

    /// <summary>The rest of the confirmation message, the same in both forms (contract, Confirmation).</summary>
    private const string MonitorCloseAdvice = " Check the management group's alert closure setting under Administration > Settings. " +
        "SCOM can refuse closure while the monitor is unhealthy, or reset its health when the alert closes. " +
        "Explain the applicable setting and ask the user to confirm the close before calling again with confirmMonitorClose: true.";

    /// <summary>The largest SQL <c>datetime</c> value, UTC.</summary>
    private static readonly DateTime SqlDateTimeMaxUtc = new DateTime(9999, 12, 31, 23, 59, 59, 997, DateTimeKind.Utc);

    public AlertOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    public IReadOnlyList<ResolutionState> GetResolutionStates() =>
        (IReadOnlyList<ResolutionState>)Cache.GetOrAdd(ResolutionStatesKey, _ => LoadResolutionStates());

    public RecentAlertList GetManagementGroupAlerts(DateTime sinceUtc, int limit)
    {
        if (sinceUtc.Kind != DateTimeKind.Utc)
        {
            throw new ArgumentException("Pass a DateTime with Kind == Utc.", nameof(sinceUtc));
        }

        if (limit < 1 || limit > 200)
        {
            throw new ArgumentOutOfRangeException(nameof(limit), limit, "Expected 1 to 200.");
        }

        // SQL datetime stops at 9999-12-31 23:59:59.997, so no stored alert can be raised later.
        // Rounding a later value up would pass DateTime.MaxValue and throw.
        if (sinceUtc > SqlDateTimeMaxUtc)
        {
            return new RecentAlertList(sinceUtc, limit, false, new ReadOnlyCollection<RecentAlert>(Array.Empty<RecentAlert>()));
        }

        var since = CeilingToSqlDateTime(sinceUtc);
        var total = CountRaisedAtOrAfter(since);

        if (total == 0)
        {
            return new RecentAlertList(since, limit, false, new ReadOnlyCollection<RecentAlert>(Array.Empty<RecentAlert>()));
        }

        var (cutoff, expected) = total > limit ? FindCutoff(since, total, limit) : (since, total);

        if (expected > MaximumRead)
        {
            throw TooManyAtCutoff();
        }

        var rows = new List<AlertRow>();

        using (var reader = Connection.Group.OperationalData.GetPartialMonitoringAlertReader(
            new MonitoringAlertCriteria(TimeRaisedAtOrAfter(cutoff)), null, LeanAlertProperties))
        {
            reader.BufferSize = Math.Min(Math.Max(expected + 1, 100), MaximumRead);

            while (reader.Read())
            {
                if (rows.Count == MaximumRead)
                {
                    throw TooManyAtCutoff();
                }

                rows.Add(ToRow(reader.GetPartialMonitoringAlert()));
            }
        }

        var truncated = total > limit || rows.Count > limit;

        var stateNames = new Dictionary<int, string>();
        foreach (var state in GetResolutionStates())
        {
            stateNames[state.Code] = state.Name;
        }

        var array = rows
            .OrderByDescending(r => r.TimeRaised)
            .ThenBy(r => r.Id)
            .Take(limit)
            .Select(r => ToRecentAlert(r, stateNames))
            .ToArray();

        return new RecentAlertList(since, limit, truncated, new ReadOnlyCollection<RecentAlert>(array));
    }

    /// <summary>
    /// The cached catalogue's name for <paramref name="code"/>, or null when it has none; a miss
    /// marks the cache dirty (story 010 research R3) and changes nothing else.
    /// </summary>
    private string? NameFromCatalogue(Dictionary<int, string> stateNames, int code)
    {
        if (stateNames.TryGetValue(code, out var name))
        {
            return name;
        }

        MarkCacheDirty();
        return null;
    }

    public AlertDetails.AlertDetail? GetAlert(Guid id, bool includeContext = true, bool includeHistory = false,
        bool includeKnowledge = false, bool includeCustomFields = false, CancellationToken cancellationToken = default)
    {
        // Research R1: the partial reader filtered on Id. LastModified is required or the server
        // refuses the query; Parameters makes Name and Description the formatted text and is not
        // read; the lastModified argument is a changed-since filter and stays null.
        var properties = new List<MonitoringAlertProperty>
        {
            MonitoringAlertProperty.Id,
            MonitoringAlertProperty.Name,
            MonitoringAlertProperty.Parameters,
            MonitoringAlertProperty.Description,
            MonitoringAlertProperty.Severity,
            MonitoringAlertProperty.Priority,
            MonitoringAlertProperty.ResolutionState,
            MonitoringAlertProperty.TimeRaised,
            MonitoringAlertProperty.LastModified,
            MonitoringAlertProperty.RepeatCount,
            MonitoringAlertProperty.Owner,
            MonitoringAlertProperty.IsMonitorAlert,
            MonitoringAlertProperty.RuleId,
            MonitoringAlertProperty.ProblemId,
            MonitoringAlertProperty.ClassId,
            MonitoringAlertProperty.MonitoringObjectId,
            MonitoringAlertProperty.MonitoringObjectDisplayName,
            MonitoringAlertProperty.MonitoringObjectPath,
            MonitoringAlertProperty.PrincipalName,
            MonitoringAlertProperty.Category,
            MonitoringAlertProperty.TimeAdded,
            MonitoringAlertProperty.TimeResolved,
            MonitoringAlertProperty.ResolvedBy,
            MonitoringAlertProperty.LastModifiedBy,
            MonitoringAlertProperty.TicketId,
        };
        if (includeContext)
        {
            properties.Add(MonitoringAlertProperty.Context);
        }

        if (includeCustomFields)
        {
            properties.AddRange(DetailCustomFields);
        }

        IDictionary<MonitoringAlertProperty, object>? row = null;

        cancellationToken.ThrowIfCancellationRequested();
        using (var reader = Connection.Group.OperationalData.GetPartialMonitoringAlertReader(
            new MonitoringAlertCriteria(IdEquals(id)), null, properties.ToArray()))
        {
            if (reader.Read())
            {
                row = reader.GetPartialMonitoringAlert();
            }
        }

        if (row is null)
        {
            return null;
        }

        var isMonitorAlert = (bool)Required(row, MonitoringAlertProperty.IsMonitorAlert, nameof(MonitoringAlertProperty.IsMonitorAlert));

        // Research R2: RuleId holds the raising workflow's ID for both kinds (ProblemId differs on
        // a rule alert). It is the monitor's ID on a monitor alert, so it must be looked up as a
        // monitor there: reading it as a rule is the spec's likely mistake.
        var workflowId = (Guid)Required(row, MonitoringAlertProperty.RuleId, nameof(MonitoringAlertProperty.RuleId));
        var classId = (Guid)Required(row, MonitoringAlertProperty.ClassId, nameof(MonitoringAlertProperty.ClassId));
        var code = Convert.ToInt32(Required(row, MonitoringAlertProperty.ResolutionState, nameof(MonitoringAlertProperty.ResolutionState)), CultureInfo.InvariantCulture);

        var names = GetResolutionStates().ToDictionary(state => state.Code, state => state.Name);
        var stateName = NameFromCatalogue(names, code);

        string? Text(MonitoringAlertProperty property) => NullIfEmpty(Required(row, property, property.ToString())?.ToString());
        DateTime? Time(MonitoringAlertProperty property) =>
            Required(row, property, property.ToString()) is DateTime time ? AsScomUtc(time) : null;

        var source = new AlertSource(
            (Guid)Required(row, MonitoringAlertProperty.MonitoringObjectId, nameof(MonitoringAlertProperty.MonitoringObjectId)),
            Text(MonitoringAlertProperty.MonitoringObjectDisplayName) ?? string.Empty,
            ReadClass(classId),
            path: Text(MonitoringAlertProperty.MonitoringObjectPath),
            computer: Text(MonitoringAlertProperty.PrincipalName));
        var workflow = isMonitorAlert ? ReadMonitor(workflowId) : ReadRule(workflowId);
        var unavailable = new List<UnavailablePart>();
        var audit = includeHistory ? ReadAlertAudit(id, names, unavailable, cancellationToken) : null;
        var knowledge = includeKnowledge ? ReadAlertKnowledge(workflow, unavailable, cancellationToken) : null;

        return new AlertDetails.AlertDetail(
            (Guid)Required(row, MonitoringAlertProperty.Id, nameof(MonitoringAlertProperty.Id)),
            (string?)Required(row, MonitoringAlertProperty.Name, nameof(MonitoringAlertProperty.Name)) ?? string.Empty,
            (string?)Required(row, MonitoringAlertProperty.Description, nameof(MonitoringAlertProperty.Description)) ?? string.Empty,
            NameOf(typeof(ManagementPackAlertSeverity), Required(row, MonitoringAlertProperty.Severity, nameof(MonitoringAlertProperty.Severity))),
            NameOf(typeof(ManagementPackWorkflowPriority), Required(row, MonitoringAlertProperty.Priority, nameof(MonitoringAlertProperty.Priority))),
            new ResolutionStateRef(code, stateName),
            AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.TimeRaised, nameof(MonitoringAlertProperty.TimeRaised))),
            AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.LastModified, nameof(MonitoringAlertProperty.LastModified))),
            Convert.ToInt32(Required(row, MonitoringAlertProperty.RepeatCount, nameof(MonitoringAlertProperty.RepeatCount)), CultureInfo.InvariantCulture),
            source,
            workflow,
            context: includeContext ? CapContext(Text(MonitoringAlertProperty.Context)) : null,
            owner: Text(MonitoringAlertProperty.Owner),
            category: Text(MonitoringAlertProperty.Category),
            timeAdded: Time(MonitoringAlertProperty.TimeAdded),
            timeResolved: Time(MonitoringAlertProperty.TimeResolved),
            resolvedBy: Text(MonitoringAlertProperty.ResolvedBy),
            lastModifiedBy: Text(MonitoringAlertProperty.LastModifiedBy),
            ticketId: Text(MonitoringAlertProperty.TicketId),
            customFields: includeCustomFields ? ReadAlertCustomFields(Text) : null,
            knowledge: knowledge,
            history: audit?.Entries,
            historyTruncated: audit?.Truncated,
            unavailable: NoneIfEmpty(unavailable));
    }

    public AlertActions? GetAlertActions(Guid alertId, int limit, bool writes)
    {
        // 1. Story 005's read. Null gives the not-found error.
        var detail = GetAlert(alertId, includeContext: false);
        if (detail is null)
        {
            return null;
        }

        // alert and update are always returned once the alert is read (research R8).
        var alert = new AlertActionsAlert(detail.Id, detail.Name, detail.ResolutionState, detail.RaisedBy, detail.Source);
        var update = writes
            ? new AlertUpdateOption(AlertActions.UpdateToolName, AlertUpdateRequest.ChangeInputs)
            : new AlertUpdateOption(AlertActions.ConsoleRunWith, AlertUpdateRequest.ChangeInputs,
                "In the Operations console, open the alert to review or change its properties and add a history comment.");
        var unavailable = new List<UnavailablePart>();

        // 2. The object, as story 007 reads it.
        PartialMonitoringObject? @object = null;
        try
        {
            @object = Connection.Group.EntityObjects.GetObject<PartialMonitoringObject>(detail.Source.Id, new ObjectQueryOptions());
            if (@object is null)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Object, "SCOM returned no object with ID " + detail.Source.Id.ToString("D") + "."));
            }
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Object, ex.Message));
        }

        if (@object is null)
        {
            return new AlertActions(alert, update, unavailable: unavailable.AsReadOnly());
        }

        // 3. The tasks.
        AlertTaskList? tasks = null;
        try
        {
            tasks = AlertActionReads.Tasks(Connection.Group, @object, limit, writes);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Tasks, ex.Message));
        }

        // A rule's alert gets update and tasks only (research R2).
        if (detail.RaisedBy.Kind != AlertWorkflow.MonitorKind)
        {
            return new AlertActions(alert, update, tasks: tasks, unavailable: NoneIfEmpty(unavailable));
        }

        // 4. The fresh monitor read, the state, the type, the diagnostics and the recoveries.
        var monitorId = detail.RaisedBy.Id;
        AlertResetOption? reset = null;
        AlertRecalculateOption? recalculate = null;

        ManagementPackMonitor? monitor = null;
        MonitorFacts? facts = null;
        try
        {
            (monitor, facts) = ReadMonitorFresh(monitorId);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Monitor, ex.Message));
        }

        if (monitor is not null && facts is not null)
        {
            MonitoringState? row = null;
            var stateRead = false;
            try
            {
                row = MonitorStateRead.Read(@object, monitor);
                stateRead = true;
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.State, ex.Message));
            }

            if (stateRead)
            {
                // Research R5: a stored row is not null and has an Id. With none, Not monitored.
                var stored = row is not null && row.Id.HasValue;
                var health = stored ? row!.HealthState : HealthState.Uninitialized;
                var available = stored && health != HealthState.Uninitialized;
                DateTime? lastModified = stored && row!.LastTimeModified is DateTime modified ? AsScomUtc(modified) : null;

                reset = new AlertResetOption(
                    AlertActions.ConsoleRunWith,
                    AlertActionReads.ResetHint,
                    new AlertActionMonitor(facts.Id, facts.Name, displayName: facts.DisplayName, kind: facts.Kind),
                    ObjectOperations.Words(health),
                    available,
                    facts.AutoResolve,
                    stateLastModified: lastModified);

                // The type is read only for a unit monitor; the others are never offered it.
                if (facts.Kind == WorkflowDetail.UnitMonitorType && facts.UnitMonitorTypeId is Guid typeId)
                {
                    try
                    {
                        var onDemand = HasOnDemandDetection(typeId);
                        recalculate = new AlertRecalculateOption(AlertActions.ConsoleRunWith, AlertActionReads.RecalculateHint, available && onDemand);
                    }
                    catch (Exception ex)
                    {
                        unavailable.Add(new UnavailablePart(UnavailablePart.MonitorType, ex.Message));
                    }
                }
                else
                {
                    recalculate = new AlertRecalculateOption(AlertActions.ConsoleRunWith, AlertActionReads.RecalculateHint, false);
                }
            }
        }

        AlertDiagnosticList? diagnostics = null;
        try
        {
            diagnostics = AlertActionReads.Diagnostics(Connection.Group, @object, monitorId, limit, writes);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Diagnostics, ex.Message));
        }

        AlertRecoveryList? recoveries = null;
        try
        {
            recoveries = AlertActionReads.Recoveries(Connection.Group, @object, monitorId, limit, writes);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Recoveries, ex.Message));
        }

        return new AlertActions(alert, update, reset, recalculate, diagnostics, recoveries, tasks, NoneIfEmpty(unavailable));
    }

    private static IReadOnlyList<UnavailablePart>? NoneIfEmpty(List<UnavailablePart> parts) =>
        parts.Count == 0 ? null : parts.AsReadOnly();

    /// <summary>
    /// The cached facts of monitor <paramref name="id"/> while they are unexpired; otherwise one
    /// read, stored. Null when SCOM doesn't find the monitor, and nothing is stored. Other failures
    /// propagate (story 011 research R4).
    /// </summary>
    private MonitorFacts? LookupMonitor(Guid id)
    {
        var key = MonitorKeyPrefix + id.ToString("D");
        var now = DateTime.UtcNow;
        if (Cache.TryGetValue(key, out var cached)
            && cached is Timed<MonitorFacts> timed
            && (now - timed.ReadAtUtc).TotalSeconds <= ConfigurationCacheSeconds)
        {
            return timed.Value;
        }

        ManagementPackMonitor? monitor;
        try
        {
            monitor = Connection.Group.Monitoring.GetMonitor(id);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        if (monitor is null)
        {
            return null;
        }

        var facts = new MonitorFacts(monitor);
        Cache[key] = new Timed<MonitorFacts>(facts, now);
        return facts;
    }

    /// <summary>
    /// One fresh read of monitor <paramref name="id"/>, for the state read, which needs SCOM's own
    /// monitor object (story 011 research R4). On a miss it stores the facts. On an unexpired hit it
    /// compares them, marks the cache dirty when they differ without refreshing it, and returns the
    /// cached facts, so one result's monitor names agree. When SCOM doesn't find the monitor and an
    /// unexpired entry exists, it marks the cache dirty before the failure propagates; callers never
    /// fall back to the entry.
    /// </summary>
    private (ManagementPackMonitor Monitor, MonitorFacts Facts) ReadMonitorFresh(Guid id, bool cacheOnMiss = true)
    {
        var key = MonitorKeyPrefix + id.ToString("D");
        var now = DateTime.UtcNow;
        Timed<MonitorFacts>? entry = null;
        if (Cache.TryGetValue(key, out var cached)
            && cached is Timed<MonitorFacts> timed
            && (now - timed.ReadAtUtc).TotalSeconds <= ConfigurationCacheSeconds)
        {
            entry = timed;
        }

        ManagementPackMonitor? monitor;
        try
        {
            monitor = Connection.Group.Monitoring.GetMonitor(id);
        }
        catch (ObjectNotFoundException)
        {
            if (entry is not null)
            {
                MarkCacheDirty();
            }

            throw;
        }

        if (monitor is null)
        {
            if (entry is not null)
            {
                MarkCacheDirty();
            }

            throw new InvalidOperationException("SCOM returned no monitor with ID " + id.ToString("D") + ".");
        }

        var fresh = new MonitorFacts(monitor);
        if (entry is null)
        {
            if (cacheOnMiss)
            {
                Cache[key] = new Timed<MonitorFacts>(fresh, now);
            }

            return (monitor, fresh);
        }

        if (!entry.Value.SameAs(fresh))
        {
            MarkCacheDirty();
        }

        return (monitor, entry.Value);
    }

    /// <summary>
    /// Whether unit monitor type <paramref name="typeId"/> declares on-demand detection, cached
    /// while unexpired. A failed read stores nothing and propagates. There is no fresh read, so
    /// this never marks the cache dirty (story 011 spec FR-006).
    /// </summary>
    private bool HasOnDemandDetection(Guid typeId)
    {
        var key = MonitorTypeKeyPrefix + typeId.ToString("D");
        var now = DateTime.UtcNow;
        if (Cache.TryGetValue(key, out var cached)
            && cached is Timed<bool> timed
            && (now - timed.ReadAtUtc).TotalSeconds <= ConfigurationCacheSeconds)
        {
            return timed.Value;
        }

        var type = Connection.Group.Monitoring.GetUnitMonitorType(typeId);
        var onDemand = type?.OnDemandDetectionCollection is { Count: > 0 };
        Cache[key] = new Timed<bool>(onDemand, now);
        return onDemand;
    }

    public AlertUpdateOutcome UpdateAlert(AlertUpdateRequest request)
    {
        // Story 028, FR-008: a lost connection is never retried here. Once Update has been sent,
        // SCOM may or may not have stored it, and the caller is told so.
        var sent = false;
        try
        {
            return UpdateAlertOnce(request, ref sent);
        }
        catch (Exception error) when (ConnectionFailure.IsLost(error))
        {
            var alertId = request.AlertId.ToString("D");
            if (sent)
            {
                throw new WriteOutcomeUnknownException(request.AlertId, error);
            }

            throw new ScomConnectionLostException(
                "The SCOM connection was lost before the update to alert " + alertId +
                " was sent, so nothing was stored. Call scom_update_alert again; the next call reconnects.", error);
        }
    }

    private AlertUpdateOutcome UpdateAlertOnce(AlertUpdateRequest request, ref bool sent)
    {
        var id = request.AlertId;

        // Step 2, research R3: the cached catalogue, and on a miss one fresh read that serves this
        // call only and is not stored.
        var catalogue = GetResolutionStates();
        if (request.ResolutionState is int requested && !HasCode(catalogue, requested))
        {
            var fresh = LoadResolutionStates();
            if (fresh.Any(s => !HasCode(catalogue, s.Code)))
            {
                MarkCacheDirty();
            }

            catalogue = fresh;
            if (!HasCode(catalogue, requested))
            {
                return AlertUpdateOutcome.Refused(
                    "Resolution state " + requested.ToString(CultureInfo.InvariantCulture) + " is not in this management group's catalogue. Use a code from scom_list_resolution_states.");
            }
        }

        // Steps 3 to 7, research R7: a first ConcurrentUpdateException goes back to the load once.
        // SCOM stores nothing from a rejected write, so the retry cannot write twice.
        for (var attempt = 1; ; attempt++)
        {
            // A rejected attempt stored nothing, so only this attempt's send counts.
            sent = false;
            List<string> changed;
            HashSet<Guid> before;
            MonitoringAlert alert;

            try
            {
                // Research R2: the full object, the only one with the setters and Update. Not
                // GetMonitoringAlert(Guid) or Refresh(), which can go through the SDK's alert cache.
                var alerts = Connection.Group.OperationalData.GetMonitoringAlerts(new MonitoringAlertCriteria(IdEquals(id)), null);
                if (alerts is null || alerts.Count == 0)
                {
                    return AlertUpdateOutcome.NotFound();
                }

                if (alerts.Count > 1)
                {
                    return AlertUpdateOutcome.Refused(
                        "SCOM returned " + alerts.Count.ToString(CultureInfo.InvariantCulture) + " alerts for ID " + id.ToString("D") + ".");
                }

                alert = alerts[0];
                changed = Compare(alert, request);

                if (changed.Count == 0 && request.Comment is null)
                {
                    // Step 4: nothing differs and no comment, so no Update: SCOM writes a history
                    // row and moves LastModified on every Update, even an empty one.
                    var stored = ReadBack(id, catalogue);
                    return stored is null
                        ? AlertUpdateOutcome.NotFound()
                        : AlertUpdateOutcome.Updated(stored, new ReadOnlyCollection<string>(changed));
                }

                // Step 5, research R6.
                if (request.ResolutionState == ClosedCode
                    && alert.ResolutionState != ClosedCode
                    && alert.IsMonitorAlert
                    && !request.ConfirmMonitorClose)
                {
                    return AlertUpdateOutcome.ConfirmationNeeded(AskMonitorClose(alert));
                }

                // Step 6, research R5: the history row IDs before the write.
                before = new HashSet<Guid>(alert.GetMonitoringAlertHistory().Select(h => h.Id));

                // Step 7: set only the values that differ, then the one Update call site.
                Apply(alert, request, changed);
                sent = true;
                alert.Update(request.Comment);
            }
            catch (ConcurrentUpdateException) when (attempt == 1)
            {
                continue;
            }
            catch (ConcurrentUpdateException)
            {
                return AlertUpdateOutcome.Refused(
                    "Alert " + id.ToString("D") + " changed while it was being updated, and changed again on the retry. Nothing from this call was stored. Read it again with scom_get_alert and retry.");
            }
            catch (ObjectNotFoundException)
            {
                return AlertUpdateOutcome.NotFound();
            }
            // Later SDKs expose a distinct refusal for closing an unhealthy monitor alert.
            // The 2016 reference assemblies contain its base type only.
            catch (EnterpriseManagementException ex) when (
                ex.GetType().FullName == "Microsoft.EnterpriseManagement.Common.AlertMonitorUnhealthyException")
            {
                return AlertUpdateOutcome.Refused(
                    "SCOM refused to close alert " + id.ToString("D") + " because the monitor that raised it is still unhealthy. Reset the monitor's health, or fix the problem, so the alert can close. SCOM recorded the refused attempt in the alert's history; the comment was not stored. Check the alert with scom_get_alert.");
            }
            catch (UnauthorizedAccessMonitoringException)
            {
                // Also catches the derived UnauthorizedAccessEnterpriseManagementException.
                return AlertUpdateOutcome.Refused(
                    "This server's SCOM account is not allowed to update alerts. It needs the Operator role or higher.");
            }

            // Step 8, research R5: a fresh read, never the local copy, and the newest new history row.
            var updated = ReadBack(id, catalogue);
            if (updated is null)
            {
                return AlertUpdateOutcome.NotFound();
            }

            // The update is confirmed by the read-back above. A connection lost while the history row is
            // looked up leaves that row out (it is optional) rather than making the outcome unknown.
            AlertDetails.AlertHistoryEntry? entry;
            try
            {
                entry = alert.GetMonitoringAlertHistory()
                    .Where(h => !before.Contains(h.Id))
                    .OrderByDescending(h => h.TimeModified)
                    .Select(h => new AlertDetails.AlertHistoryEntry(AsScomUtc(h.TimeModified), h.ModifiedBy ?? string.Empty, comments: NullIfEmpty(h.Comments)))
                    .FirstOrDefault();
            }
            catch (Exception error) when (ConnectionFailure.IsLost(error))
            {
                entry = null;
            }

            return AlertUpdateOutcome.Updated(updated, new ReadOnlyCollection<string>(changed), entry);
        }
    }

    public AlertAfterUnknownUpdate? ReadAfterUnknownUpdate(Guid alertId)
    {
        var current = ReadBack(alertId, GetResolutionStates());
        if (current is null)
        {
            return null;
        }

        var alerts = Connection.Group.OperationalData.GetMonitoringAlerts(new MonitoringAlertCriteria(IdEquals(alertId)), null);
        var history = alerts is { Count: 1 }
            ? alerts[0].GetMonitoringAlertHistory()
                .OrderByDescending(h => h.TimeModified)
                .Take(RecentHistoryRows)
                .Select(h => new AlertDetails.AlertHistoryEntry(AsScomUtc(h.TimeModified), h.ModifiedBy ?? string.Empty, comments: NullIfEmpty(h.Comments)))
                .ToList()
            : new List<AlertDetails.AlertHistoryEntry>();
        return new AlertAfterUnknownUpdate(current, history.AsReadOnly());
    }

    private static bool HasCode(IReadOnlyList<ResolutionState> catalogue, int code) => catalogue.Any(s => s.Code == code);

    /// <summary>
    /// Research R2: the fields whose requested value differs from the stored one, in the input
    /// table's order. Text is compared ordinally, and null and "" both mean empty.
    /// </summary>
    private static List<string> Compare(MonitoringAlert alert, AlertUpdateRequest request)
    {
        var changed = new List<string>();

        if (request.ResolutionState is int code && alert.ResolutionState != code)
        {
            changed.Add(AlertUpdateRequest.ResolutionStateField);
        }

        foreach (var field in TextFields())
        {
            var target = Target(request, field);
            if (target is not null && !string.Equals(StoredText(alert, field) ?? string.Empty, target, StringComparison.Ordinal))
            {
                changed.Add(field);
            }
        }

        return changed;
    }

    /// <summary>Research R4: sets the changed fields on the local copy; clearing writes "".</summary>
    private static void Apply(MonitoringAlert alert, AlertUpdateRequest request, List<string> changed)
    {
        foreach (var field in changed)
        {
            if (field == AlertUpdateRequest.ResolutionStateField)
            {
                // The Host checked 0 to 255, and the catalogue check passed.
                alert.ResolutionState = (byte)request.ResolutionState!.Value;
            }
            else
            {
                SetText(alert, field, Target(request, field)!);
            }
        }
    }

    /// <summary>The text fields in the input table's order: owner, ticketId, customField1 to customField10.</summary>
    private static IEnumerable<string> TextFields()
    {
        yield return AlertUpdateRequest.OwnerField;
        yield return AlertUpdateRequest.TicketIdField;
        for (var n = AlertUpdateRequest.FirstCustomField; n <= AlertUpdateRequest.LastCustomField; n++)
        {
            yield return AlertUpdateRequest.CustomFieldName(n);
        }
    }

    /// <summary>The value the request asks for: the text to set, "" to clear, or null when the field is untouched.</summary>
    private static string? Target(AlertUpdateRequest request, string field)
    {
        if (request.Clear.Contains(field))
        {
            return string.Empty;
        }

        if (field == AlertUpdateRequest.OwnerField)
        {
            return request.Owner;
        }

        if (field == AlertUpdateRequest.TicketIdField)
        {
            return request.TicketId;
        }

        return request.CustomFields.TryGetValue(CustomFieldNumber(field), out var value) ? value : null;
    }

    private static int CustomFieldNumber(string field) =>
        int.Parse(field.Substring("customField".Length), NumberStyles.None, CultureInfo.InvariantCulture);

    private static string? StoredText(MonitoringAlert alert, string field)
    {
        switch (field)
        {
            case AlertUpdateRequest.OwnerField:
                return alert.Owner;
            case AlertUpdateRequest.TicketIdField:
                return alert.TicketId;
        }

        switch (CustomFieldNumber(field))
        {
            case 1: return alert.CustomField1;
            case 2: return alert.CustomField2;
            case 3: return alert.CustomField3;
            case 4: return alert.CustomField4;
            case 5: return alert.CustomField5;
            case 6: return alert.CustomField6;
            case 7: return alert.CustomField7;
            case 8: return alert.CustomField8;
            case 9: return alert.CustomField9;
            case 10: return alert.CustomField10;
            default: throw new ArgumentOutOfRangeException(nameof(field), field, "Not an alert text field.");
        }
    }

    /// <summary>Research R4: a switch on the field, not reflection.</summary>
    private static void SetText(MonitoringAlert alert, string field, string value)
    {
        switch (field)
        {
            case AlertUpdateRequest.OwnerField:
                alert.Owner = value;
                return;
            case AlertUpdateRequest.TicketIdField:
                alert.TicketId = value;
                return;
        }

        switch (CustomFieldNumber(field))
        {
            case 1: alert.CustomField1 = value; break;
            case 2: alert.CustomField2 = value; break;
            case 3: alert.CustomField3 = value; break;
            case 4: alert.CustomField4 = value; break;
            case 5: alert.CustomField5 = value; break;
            case 6: alert.CustomField6 = value; break;
            case 7: alert.CustomField7 = value; break;
            case 8: alert.CustomField8 = value; break;
            case 9: alert.CustomField9 = value; break;
            case 10: alert.CustomField10 = value; break;
            default: throw new ArgumentOutOfRangeException(nameof(field), field, "Not an alert text field.");
        }
    }

    /// <summary>
    /// Research R6: the monitor-close question. The monitor and its state are read only now, and
    /// any failure leaves that part out: the tool still asks.
    /// </summary>
    private MonitorCloseConfirmation AskMonitorClose(MonitoringAlert alert)
    {
        // RuleId holds the monitor's ID on a monitor's alert (story 005 research R2).
        var monitorId = alert.RuleId;

        // Story 011 research R4: the fresh read fills or checks the monitor cache. When it fails,
        // the display name and the state are left out, even when a cache entry exists.
        ManagementPackMonitor? monitor = null;
        MonitorFacts? facts = null;
        try
        {
            (monitor, facts) = ReadMonitorFresh(monitorId);
        }
        catch (Exception)
        {
            monitor = null;
            facts = null;
        }

        string? state = null;
        if (monitor is not null)
        {
            try
            {
                var @object = Connection.Group.EntityObjects.GetObject<PartialMonitoringObject>(alert.MonitoringObjectId, new ObjectQueryOptions());
                var found = @object is null ? null : MonitorStateRead.Read(@object, monitor);
                if (found is not null)
                {
                    state = ObjectOperations.Words(found.HealthState);
                }
            }
            catch (Exception)
            {
                state = null;
            }
        }

        var displayName = facts is null ? null : facts.DisplayName ?? NullIfEmpty(facts.Name);
        var message = (state is null
            ? MonitorStateUnknownLead
            : string.Format(CultureInfo.InvariantCulture, MonitorStateKnownLead, state)) + MonitorCloseAdvice;

        return new MonitorCloseConfirmation(
            MonitorCloseConfirmation.MonitorAlertCloseReason,
            alert.Id,
            new AlertMonitorRef(monitorId, displayName: displayName),
            message,
            monitorState: state);
    }

    /// <summary>
    /// Research R5: one partial read by ID after the write, never the local copy. Null when SCOM
    /// has no row. The state is named from <paramref name="catalogue"/>, the copy the check used.
    /// </summary>
    private UpdatedAlert? ReadBack(Guid id, IReadOnlyList<ResolutionState> catalogue)
    {
        // LastModified is required or the server refuses the query; Parameters makes Name the
        // formatted name and is not returned; the lastModified argument is a changed-since filter
        // and stays null.
        var properties = new[]
        {
            MonitoringAlertProperty.Id,
            MonitoringAlertProperty.Name,
            MonitoringAlertProperty.Parameters,
            MonitoringAlertProperty.ResolutionState,
            MonitoringAlertProperty.Owner,
            MonitoringAlertProperty.TicketId,
            MonitoringAlertProperty.CustomField1,
            MonitoringAlertProperty.CustomField2,
            MonitoringAlertProperty.CustomField3,
            MonitoringAlertProperty.CustomField4,
            MonitoringAlertProperty.CustomField5,
            MonitoringAlertProperty.CustomField6,
            MonitoringAlertProperty.CustomField7,
            MonitoringAlertProperty.CustomField8,
            MonitoringAlertProperty.CustomField9,
            MonitoringAlertProperty.CustomField10,
            MonitoringAlertProperty.LastModified,
            MonitoringAlertProperty.LastModifiedBy,
            MonitoringAlertProperty.TimeResolved,
            MonitoringAlertProperty.ResolvedBy,
        };

        IDictionary<MonitoringAlertProperty, object>? row = null;

        using (var reader = Connection.Group.OperationalData.GetPartialMonitoringAlertReader(
            new MonitoringAlertCriteria(IdEquals(id)), null, properties))
        {
            if (reader.Read())
            {
                row = reader.GetPartialMonitoringAlert();
            }
        }

        if (row is null)
        {
            return null;
        }

        var code = Convert.ToInt32(Required(row, MonitoringAlertProperty.ResolutionState, nameof(MonitoringAlertProperty.ResolutionState)), CultureInfo.InvariantCulture);
        var stateName = catalogue.FirstOrDefault(s => s.Code == code)?.Name;

        string? Text(MonitoringAlertProperty property, string propertyName) => NullIfEmpty((string?)Required(row, property, propertyName));

        return new UpdatedAlert(
            (Guid)Required(row, MonitoringAlertProperty.Id, nameof(MonitoringAlertProperty.Id)),
            (string?)Required(row, MonitoringAlertProperty.Name, nameof(MonitoringAlertProperty.Name)) ?? string.Empty,
            new ResolutionStateRef(code, stateName),
            AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.LastModified, nameof(MonitoringAlertProperty.LastModified))),
            (string?)Required(row, MonitoringAlertProperty.LastModifiedBy, nameof(MonitoringAlertProperty.LastModifiedBy)) ?? string.Empty,
            owner: Text(MonitoringAlertProperty.Owner, nameof(MonitoringAlertProperty.Owner)),
            ticketId: Text(MonitoringAlertProperty.TicketId, nameof(MonitoringAlertProperty.TicketId)),
            customField1: Text(MonitoringAlertProperty.CustomField1, nameof(MonitoringAlertProperty.CustomField1)),
            customField2: Text(MonitoringAlertProperty.CustomField2, nameof(MonitoringAlertProperty.CustomField2)),
            customField3: Text(MonitoringAlertProperty.CustomField3, nameof(MonitoringAlertProperty.CustomField3)),
            customField4: Text(MonitoringAlertProperty.CustomField4, nameof(MonitoringAlertProperty.CustomField4)),
            customField5: Text(MonitoringAlertProperty.CustomField5, nameof(MonitoringAlertProperty.CustomField5)),
            customField6: Text(MonitoringAlertProperty.CustomField6, nameof(MonitoringAlertProperty.CustomField6)),
            customField7: Text(MonitoringAlertProperty.CustomField7, nameof(MonitoringAlertProperty.CustomField7)),
            customField8: Text(MonitoringAlertProperty.CustomField8, nameof(MonitoringAlertProperty.CustomField8)),
            customField9: Text(MonitoringAlertProperty.CustomField9, nameof(MonitoringAlertProperty.CustomField9)),
            customField10: Text(MonitoringAlertProperty.CustomField10, nameof(MonitoringAlertProperty.CustomField10)),
            timeResolved: Required(row, MonitoringAlertProperty.TimeResolved, nameof(MonitoringAlertProperty.TimeResolved)) is DateTime resolved ? AsScomUtc(resolved) : null,
            resolvedBy: Text(MonitoringAlertProperty.ResolvedBy, nameof(MonitoringAlertProperty.ResolvedBy)));
    }

    /// <summary>
    /// The monitor that raised an alert, through the monitor cache (story 011 research R4); kind
    /// and ID only when it no longer exists.
    /// </summary>
    private AlertWorkflow ReadMonitor(Guid id)
    {
        var facts = LookupMonitor(id);

        return facts is null
            ? new AlertWorkflow(AlertWorkflow.MonitorKind, id)
            : new AlertWorkflow(AlertWorkflow.MonitorKind, id, name: facts.Name, displayName: facts.DisplayName, managementPack: facts.ManagementPack);
    }

    /// <summary>The rule that raised an alert; kind and ID only when it no longer exists.</summary>
    private AlertWorkflow ReadRule(Guid id)
    {
        ManagementPackRule? rule;
        try
        {
            rule = Connection.Group.Monitoring.GetRule(id);
        }
        catch (ObjectNotFoundException)
        {
            rule = null;
        }

        return rule is null
            ? new AlertWorkflow(AlertWorkflow.RuleKind, id)
            : new AlertWorkflow(AlertWorkflow.RuleKind, id, name: rule.Name, displayName: NullIfEmpty(rule.DisplayName), managementPack: ToPackRef(rule.GetManagementPack()));
    }

    /// <summary>The source object's class; ID only when it cannot be read.</summary>
    private AlertClassRef ReadClass(Guid id)
    {
        ManagementPackClass? @class;
        try
        {
            @class = Connection.Group.EntityTypes.GetClass(id);
        }
        catch (ObjectNotFoundException)
        {
            @class = null;
        }

        return new AlertClassRef(id, displayName: @class is null ? null : NullIfEmpty(@class.DisplayName));
    }

    internal static ManagementPackRef? ToPackRef(ManagementPack? pack) =>
        pack is null ? null : new ManagementPackRef(pack.Name, pack.Sealed, displayName: NullIfEmpty(pack.DisplayName));

    /// <summary>
    /// The context cut to <see cref="AlertContext.MaximumLength"/> (research R5), one character
    /// shorter when the cut would split a surrogate pair.
    /// </summary>
    private static AlertContext CapContext(string? context)
    {
        if (string.IsNullOrEmpty(context))
        {
            return new AlertContext(string.Empty, false);
        }

        if (context!.Length <= AlertContext.MaximumLength)
        {
            return new AlertContext(context, false);
        }

        var length = AlertContext.MaximumLength;
        if (char.IsHighSurrogate(context[length - 1]))
        {
            length--;
        }

        return new AlertContext(context.Substring(0, length), true);
    }

    /// <summary>
    /// Reads the catalogue from SCOM. Names and IsSystem come only from the catalogue, never from
    /// a static table or the code.
    /// </summary>
    private IReadOnlyList<ResolutionState> LoadResolutionStates()
    {
        var states = Connection.Group.OperationalData.GetMonitoringAlertResolutionStates();

        if (states is null)
        {
            return new ReadOnlyCollection<ResolutionState>(Array.Empty<ResolutionState>());
        }

        var array = states
            .OrderBy(s => s.ResolutionState)
            .Select(s => new ResolutionState(s.ResolutionState, s.Name, s.IsSystem))
            .ToArray();

        return new ReadOnlyCollection<ResolutionState>(array);
    }

    private int CountRaisedAtOrAfter(DateTime utc) =>
        CountAlerts(Connection.Group, TimeRaisedAtOrAfter(utc));

    /// <summary>
    /// Called only when the window's count is over <paramref name="limit"/>.
    /// </summary>
    /// <remarks>
    /// The alert readers return rows newest <b>last-modified</b> first and cannot be asked for
    /// another order (research R1), so the first rows read are not the newest raised.
    /// Any cutoff with exactly the requested count includes all the newest raised alerts. Allow
    /// one extra row for truncation. For a dense tie keep narrowing to a one-second interval.
    /// </remarks>
    private (DateTime Cutoff, int Count) FindCutoff(DateTime sinceUtc, int count, int limit)
    {
        var lo = sinceUtc;
        var hi = CeilingToWholeSecond(DateTime.UtcNow.AddDays(1));

        if (CountRaisedAtOrAfter(hi) >= limit)
        {
            throw new InvalidOperationException("At least " + limit + " alerts are dated more than a day in the future, so the newest cannot be found.");
        }

        while (count > limit + 1 && hi - lo > TimeSpan.FromSeconds(1))
        {
            // hi is a whole second. Bisect backwards so mid is strictly above even a fractional lo.
            var halfSeconds = (hi - lo).Ticks / TimeSpan.TicksPerSecond / 2;
            var mid = hi.AddSeconds(-Math.Max(1, halfSeconds));
            var atMid = CountRaisedAtOrAfter(mid);

            if (atMid >= limit)
            {
                lo = mid;
                count = atMid;
            }
            else
            {
                hi = mid;
            }
        }

        return (lo, count);
    }

    private static InvalidOperationException TooManyAtCutoff() =>
        new InvalidOperationException("More than 10,000 alerts were raised within one second of the cut-off, so they cannot be read.");

    private static AlertRow ToRow(IDictionary<MonitoringAlertProperty, object> row)
    {
        return new AlertRow(
            (Guid)Required(row, MonitoringAlertProperty.Id, nameof(MonitoringAlertProperty.Id)),
            (string?)Required(row, MonitoringAlertProperty.Name, nameof(MonitoringAlertProperty.Name)) ?? string.Empty,
            NameOf(typeof(ManagementPackAlertSeverity), Required(row, MonitoringAlertProperty.Severity, nameof(MonitoringAlertProperty.Severity))),
            NameOf(typeof(ManagementPackWorkflowPriority), Required(row, MonitoringAlertProperty.Priority, nameof(MonitoringAlertProperty.Priority))),
            Convert.ToInt32(Required(row, MonitoringAlertProperty.ResolutionState, nameof(MonitoringAlertProperty.ResolutionState)), CultureInfo.InvariantCulture),
            AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.TimeRaised, nameof(MonitoringAlertProperty.TimeRaised))),
            AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.LastModified, nameof(MonitoringAlertProperty.LastModified))),
            (string?)Required(row, MonitoringAlertProperty.MonitoringObjectDisplayName, nameof(MonitoringAlertProperty.MonitoringObjectDisplayName)) ?? string.Empty,
            (bool)Required(row, MonitoringAlertProperty.IsMonitorAlert, nameof(MonitoringAlertProperty.IsMonitorAlert)),
            sourcePath: row.TryGetValue(MonitoringAlertProperty.MonitoringObjectPath, out var path) ? NullIfEmpty(path as string) : null,
            owner: row.TryGetValue(MonitoringAlertProperty.Owner, out var owner) ? NullIfEmpty(owner as string) : null);
    }

    /// <summary>
    /// A column's value, or a plain error naming the column when the reader did not return it
    /// (the R3 blocking condition).
    /// </summary>
    private static object Required(IDictionary<MonitoringAlertProperty, object> row, MonitoringAlertProperty property, string propertyName)
    {
        if (!row.TryGetValue(property, out var value))
        {
            throw new InvalidOperationException("The partial alert reader did not return " + propertyName + ".");
        }

        return value;
    }

    /// <summary>The enum member's name for a SCOM number, or the number as invariant text.</summary>
    internal static string NameOf(Type enumType, object value)
    {
        var n = Convert.ToInt32(value, CultureInfo.InvariantCulture);
        return Enum.GetName(enumType, n) ?? n.ToString(CultureInfo.InvariantCulture);
    }

    /// <summary>
    /// The earliest SQL <c>datetime</c> value at or after <paramref name="value"/>: whole
    /// milliseconds ending in 0, 3 or 7. Kind is kept.
    /// </summary>
    /// <remarks>
    /// Why: SQL rounds a literal to <c>datetime</c> precision before comparing, and stored times
    /// are already on that grid, so a bound snapped here is applied exactly as meant. Ported from
    /// the prototype's <c>AlertCriteriaText.CeilingToSqlDateTime</c>.
    /// </remarks>
    private static DateTime CeilingToSqlDateTime(DateTime value)
    {
        var remainder = value.Ticks % TimeSpan.TicksPerMillisecond;
        var wholeMs = remainder == 0 ? value : value.AddTicks(TimeSpan.TicksPerMillisecond - remainder);
        var digit = (int)(wholeMs.Ticks / TimeSpan.TicksPerMillisecond % 10);
        var snapped = digit == 0 ? 0 : digit <= 3 ? 3 : digit <= 7 ? 7 : 10;
        return wholeMs.AddMilliseconds(snapped - digit);
    }

    /// <summary>
    /// The criteria text for alerts raised at or after <paramref name="utc"/>.
    /// </summary>
    /// <remarks>
    /// <c>MonitoringAlertCriteria</c> takes only SCOM's expression text (no public XML
    /// constructor), the SDK passes the literal through to the server unchanged, and this is the
    /// only place criteria text is built; only typed values reach it.
    /// </remarks>
    private static string TimeRaisedAtOrAfter(DateTime utc)
    {
        if (utc.Kind != DateTimeKind.Utc)
        {
            throw new ArgumentException("Pass a DateTime with Kind == Utc.", nameof(utc));
        }

        return "TimeRaised >= '" + utc.ToString("yyyy'-'MM'-'dd'T'HH':'mm':'ss'.'fff", CultureInfo.InvariantCulture) + "'";
    }

    /// <summary>
    /// The criteria text for the alert with ID <paramref name="id"/>. Only a typed GUID reaches
    /// it, formatted by the runtime, so no caller text enters the expression.
    /// </summary>
    private static string IdEquals(Guid id) => "Id = '" + id.ToString("D") + "'";

    private static DateTime CeilingToWholeSecond(DateTime value)
    {
        var remainder = value.Ticks % TimeSpan.TicksPerSecond;
        var ticks = remainder == 0 ? value.Ticks : value.Ticks + (TimeSpan.TicksPerSecond - remainder);
        return new DateTime(ticks, DateTimeKind.Utc);
    }

    /// <summary>One alert row as read, before its resolution state is named.</summary>
    private readonly struct AlertRow
    {
        public AlertRow(
            Guid id,
            string name,
            string severity,
            string priority,
            int resolutionState,
            DateTime timeRaised,
            DateTime lastModified,
            string source,
            bool isMonitorAlert,
            string? sourcePath,
            string? owner)
        {
            Id = id;
            Name = name;
            Severity = severity;
            Priority = priority;
            ResolutionState = resolutionState;
            TimeRaised = timeRaised;
            LastModified = lastModified;
            Source = source;
            IsMonitorAlert = isMonitorAlert;
            SourcePath = sourcePath;
            Owner = owner;
        }

        public Guid Id { get; }

        public string Name { get; }

        public string Severity { get; }

        public string Priority { get; }

        public int ResolutionState { get; }

        public DateTime TimeRaised { get; }

        public DateTime LastModified { get; }

        public string Source { get; }

        public bool IsMonitorAlert { get; }
        public string? SourcePath { get; }
        public string? Owner { get; }
    }
}
