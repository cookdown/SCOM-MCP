using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>
/// One thing that happened to an object in the set: its time, source and kind, then the fields of
/// that kind. Fields of other kinds are null.
/// </summary>
public sealed class TimelineEntry
{
    /// <summary>The kind of an alert raised in the window, at <c>TimeRaised</c>.</summary>
    public const string AlertRaised = "alertRaised";

    /// <summary>The kind of an alert resolved in the window, at <c>TimeResolved</c>.</summary>
    public const string AlertResolved = "alertResolved";

    /// <summary>The kind of a collected event, at <c>TimeGenerated</c>.</summary>
    public const string Event = "event";

    /// <summary>The kind of a health change of an object's top monitor, at <c>TimeGenerated</c>.</summary>
    public const string HealthChange = "healthChange";

    /// <summary>The kind of a maintenance window that started in the window, at its start.</summary>
    public const string MaintenanceStarted = "maintenanceStarted";

    /// <summary>The kind of a maintenance window that ended in the window, at its end.</summary>
    public const string MaintenanceEnded = "maintenanceEnded";

    /// <summary>The kind of a maintenance window already open at the window's start, at that start.</summary>
    public const string MaintenanceOngoing = "maintenanceOngoing";

    /// <summary>The kind of a task run, at <c>TimeScheduled</c>.</summary>
    public const string TaskRun = "taskRun";

    public TimelineEntry(
        DateTime time,
        string source,
        string kind,
        ObjectRef? @object = null,
        IReadOnlyList<ObjectRef>? objects = null,
        Guid? alertId = null,
        string? name = null,
        string? severity = null,
        string? priority = null,
        ResolutionStateRef? resolutionState = null,
        int? number = null,
        string? publisher = null,
        string? level = null,
        string? message = null,
        bool? messageCut = null,
        DateTime? timeStored = null,
        string? oldState = null,
        string? newState = null,
        string? reason = null,
        string? comments = null,
        string? user = null,
        DateTime? start = null,
        DateTime? scheduledEnd = null,
        string? taskName = null,
        string? status = null,
        string? submittedBy = null,
        DateTime? started = null,
        DateTime? finished = null)
    {
        Time = time;
        Source = source;
        Kind = kind;
        Object = @object;
        Objects = objects;
        AlertId = alertId;
        Name = name;
        Severity = severity;
        Priority = priority;
        ResolutionState = resolutionState;
        Number = number;
        Publisher = publisher;
        Level = level;
        Message = message;
        MessageCut = messageCut;
        TimeStored = timeStored;
        OldState = oldState;
        NewState = newState;
        Reason = reason;
        Comments = comments;
        User = user;
        Start = start;
        ScheduledEnd = scheduledEnd;
        TaskName = taskName;
        Status = status;
        SubmittedBy = submittedBy;
        Started = started;
        Finished = finished;
    }

    /// <summary>When it happened, UTC.</summary>
    public DateTime Time { get; }

    /// <summary>The source it came from, one of <see cref="TimelineSourceSummary.AllSources"/>.</summary>
    public string Source { get; }

    /// <summary>What happened: one of the kind constants on this type.</summary>
    public string Kind { get; }

    /// <summary>The object it happened to, or null when <see cref="Objects"/> is set.</summary>
    public ObjectRef? Object { get; }

    /// <summary>
    /// The objects one maintenance window covered, when several share its start, end and comments;
    /// null otherwise.
    /// </summary>
    public IReadOnlyList<ObjectRef>? Objects { get; }

    /// <summary>For an alert, its ID.</summary>
    public Guid? AlertId { get; }

    /// <summary>For an alert, its name.</summary>
    public string? Name { get; }

    /// <summary>For an alert, its severity.</summary>
    public string? Severity { get; }

    /// <summary>For an alert, its priority.</summary>
    public string? Priority { get; }

    /// <summary>For an alert, its resolution state now.</summary>
    public ResolutionStateRef? ResolutionState { get; }

    /// <summary>For an event, its event number.</summary>
    public int? Number { get; }

    /// <summary>For an event, its publisher.</summary>
    public string? Publisher { get; }

    /// <summary>For an event, its level, or null when SCOM has none.</summary>
    public string? Level { get; }

    /// <summary>For an event, its message, cut at <see cref="TimelineLimits.MaximumMessageLength"/> characters.</summary>
    public string? Message { get; }

    /// <summary>For an event, whether its message was cut.</summary>
    public bool? MessageCut { get; }

    /// <summary>For an event, when SCOM stored it, UTC.</summary>
    public DateTime? TimeStored { get; }

    /// <summary>For a health change, the state before it, in the console's words.</summary>
    public string? OldState { get; }

    /// <summary>For a health change, the state after it, in the console's words.</summary>
    public string? NewState { get; }

    /// <summary>For maintenance, the window's reason.</summary>
    public string? Reason { get; }

    /// <summary>For maintenance, the window's comments, or null when there are none.</summary>
    public string? Comments { get; }

    /// <summary>For maintenance, the user who started the window.</summary>
    public string? User { get; }

    /// <summary>For maintenance, when the window started, UTC.</summary>
    public DateTime? Start { get; }

    /// <summary>For maintenance, when the window was scheduled to end, UTC.</summary>
    public DateTime? ScheduledEnd { get; }

    /// <summary>For a task run, the task's display name, or its ID when the task is gone.</summary>
    public string? TaskName { get; }

    /// <summary>For a task run, its status in SCOM's word.</summary>
    public string? Status { get; }

    /// <summary>For a task run, who submitted it, or null when SCOM has none.</summary>
    public string? SubmittedBy { get; }

    /// <summary>For a task run, when it started, UTC, or null when it has not.</summary>
    public DateTime? Started { get; }

    /// <summary>For a task run, when it finished, UTC, or null when it has not.</summary>
    public DateTime? Finished { get; }
}
