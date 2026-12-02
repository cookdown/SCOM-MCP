using System;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Operations;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Maintenance;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementPacks;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementGroupStatus;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Workflows;
using Microsoft.EnterpriseManagement;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// A scoped view of a live SCOM management group connection, exposing its operation areas.
/// The underlying SDK <c>ManagementGroup</c> is never exposed publicly: no public property,
/// method or cast returns it.
/// </summary>
public sealed class ManagementGroupConnection
{
    private readonly ManagementGroup _managementGroup;
    private int _disposed;
    private int _retired;
    private int _ownsGroup;
    private Exception? _suspect;
    private readonly Lazy<IAlertOperations> _alerts;
    private readonly Lazy<IMaintenanceOperations> _maintenance;
    private readonly Lazy<IObjectOperations> _objects;
    private readonly Lazy<IWorkflowOperations> _workflows;
    private readonly Lazy<ITimelineOperations> _timeline;
    private readonly Lazy<IPerformanceOperations> _performance;
    private readonly Lazy<IManagementPackOperations> _managementPacks;
    private readonly Lazy<IManagementGroupStatusOperations> _managementGroupStatus;

    /// <param name="managementGroup">The connected SDK management group.</param>
    /// <param name="managementServer">The endpoint used to open the connection.</param>
    /// <param name="ownsGroup">
    /// True for a first or full connect, whose wrapper created the group. False for a candidate built
    /// over the held group after an in-place reconnect, which owns it only once published
    /// (<see cref="TakeOwnership"/>).
    /// </param>
    internal ManagementGroupConnection(ManagementGroup managementGroup, string managementServer, bool ownsGroup)
    {
        _managementGroup = managementGroup;
        _ownsGroup = ownsGroup ? 1 : 0;
        _alerts = new Lazy<IAlertOperations>(() => new AlertOperations(this));
        _maintenance = new Lazy<IMaintenanceOperations>(() => new MaintenanceOperations(this));
        _objects = new Lazy<IObjectOperations>(() => new ObjectOperations(this));
        _workflows = new Lazy<IWorkflowOperations>(() => new WorkflowOperations(this));
        _timeline = new Lazy<ITimelineOperations>(() => new TimelineOperations(this));
        _performance = new Lazy<IPerformanceOperations>(() => new PerformanceOperations(this));
        _managementPacks = new Lazy<IManagementPackOperations>(() => new ManagementPackOperations(this));
        _managementGroupStatus = new Lazy<IManagementGroupStatusOperations>(() => new ManagementGroupStatusOperations(this));
        ManagementServer = managementServer;
        ManagementGroupName = managementGroup.Name;
        // The identity SCOM sees is read once, here, straight after connect.
        // Never from SCOM_USERNAME, the Credential Manager entry or WindowsIdentity.GetCurrent().
        Identity = managementGroup.GetUserName();
    }

    /// <summary>
    /// Live pass-through of the SDK connection state, false once this wrapper is retired or disposed.
    /// It still reads true after the SDK group itself is disposed; recovery (story 028) relies on
    /// the suspect mark for that case, and runs in <c>AuthorisedScomConnection</c>, never here.
    /// </summary>
    public bool IsConnected => Volatile.Read(ref _disposed) == 0 && Volatile.Read(ref _retired) == 0 && _managementGroup.IsConnected;

    /// <summary>The management server this connection was made to.</summary>
    public string ManagementServer { get; }

    /// <summary>The name of the connected management group.</summary>
    public string ManagementGroupName { get; }

    /// <summary>The identity SCOM reports for this connection, read straight after connect.</summary>
    public string Identity { get; }

    /// <summary>The alert operations area for this connection, created on first use.</summary>
    public IAlertOperations Alerts => _alerts.Value;

    /// <summary>The maintenance operations area for this connection, created on first use.</summary>
    public IMaintenanceOperations Maintenance => _maintenance.Value;

    /// <summary>The object operations area for this connection, created on first use.</summary>
    public IObjectOperations Objects => _objects.Value;

    /// <summary>The workflow operations area for this connection, created on first use.</summary>
    public IWorkflowOperations Workflows => _workflows.Value;

    /// <summary>The timeline operations area for this connection, created on first use.</summary>
    public ITimelineOperations Timeline => _timeline.Value;

    /// <summary>The performance operations area for this connection, created on first use.</summary>
    public IPerformanceOperations Performance => _performance.Value;

    /// <summary>The management pack operations area for this connection, created on first use.</summary>
    public IManagementPackOperations ManagementPacks => _managementPacks.Value;

    /// <summary>The fresh management group status operation.</summary>
    public IManagementGroupStatusOperations ManagementGroupStatus => _managementGroupStatus.Value;

    /// <summary>For operation areas inside the Adapter only. Never make this public.</summary>
    internal ManagementGroup Group => _managementGroup;

    /// <summary>
    /// The lost-connection exception seen during a call on this wrapper, or null. Set by the
    /// recovery scope's first-chance observer (story 028, research R2), because many areas turn
    /// SDK exceptions into partial results.
    /// </summary>
    internal Exception? Suspect => Volatile.Read(ref _suspect);

    internal void MarkSuspect(Exception error) => Interlocked.CompareExchange(ref _suspect, error, null);

    /// <summary>Moves ownership of the SDK group to this published in-place candidate.</summary>
    internal void TakeOwnership() => Interlocked.Exchange(ref _ownsGroup, 1);

    /// <summary>
    /// Replaced by an in-place reconnect: every created area drops its cache, the wrapper reads
    /// not connected, and it gives up the SDK group, which its successor now owns. Never disposes
    /// the group. Anything a call still running on it publishes later is unreachable.
    /// </summary>
    internal void Retire()
    {
        Interlocked.Exchange(ref _retired, 1);
        Interlocked.Exchange(ref _ownsGroup, 0);
        ClearCreatedAreas();
    }

    /// <summary>
    /// Drops every created area's cache, the timeline's included, then disposes the SDK group if
    /// this wrapper still owns it.
    /// </summary>
    internal void Dispose()
    {
        Interlocked.Exchange(ref _disposed, 1);
        ClearCreatedAreas();

        if (Interlocked.Exchange(ref _ownsGroup, 0) == 0)
        {
            return;
        }

        try
        {
            _managementGroup.Dispose();
        }
        catch (Exception)
        {
            // Disposing a broken connection commonly throws; nothing useful to do.
        }
    }

    private void ClearCreatedAreas()
    {
        Clear(_alerts);
        Clear(_maintenance);
        Clear(_objects);
        Clear(_workflows);
        Clear(_timeline);
        Clear(_performance);
        Clear(_managementPacks);
        Clear(_managementGroupStatus);
    }

    private static void Clear<TArea>(Lazy<TArea> area) where TArea : IOperations
    {
        if (!area.IsValueCreated)
        {
            return;
        }

        try
        {
            area.Value.ClearCache();
        }
        catch (Exception)
        {
            // Clearing in-process state is not expected to fail; never let it block a reconnect.
        }
    }
}
