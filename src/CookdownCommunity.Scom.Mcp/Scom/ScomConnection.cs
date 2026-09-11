using System;
using System.Security.Principal;
using System.Threading;
using Microsoft.EnterpriseManagement;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using CookdownCommunity.Scom.Mcp.Options;

namespace CookdownCommunity.Scom.Mcp.Scom;

/// <summary>
/// A lazily established, self-healing connection to a SCOM management group.
/// </summary>
/// <remarks>
/// One connection, not a per-identity dictionary as in Dashboard Server: this is a stdio child
/// process of one client, running as one Windows user. SCOM applies that user's role scoping
/// server-side, so there is no credential to hold and no access decision to make here.
/// <para>
/// <c>ManagementGroup</c> can lose its connection without throwing until the next call, so
/// health is verified at most once per interval rather than on every request.
/// </para>
/// </remarks>
public sealed class ScomConnection : IScomConnection, IDisposable
{
    private readonly ScomOptions _options;
    private readonly ILogger<ScomConnection> _logger;
    private readonly object _connectLock = new object();
    private readonly object _checkLock = new object();
    private readonly string _identity;

    private volatile ManagementGroup? _managementGroup;
    private Timer? _checkTimer;
    private volatile bool _checkDue;
    private bool _disposed;

    public ScomConnection(IOptions<ScomOptions> options, ILogger<ScomConnection> logger)
    {
        _options = options.Value;
        _logger = logger;
        _identity = WindowsIdentity.GetCurrent().Name;
    }

    public ManagementGroup ManagementGroup
    {
        get
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(ScomConnection));
            }

            var managementGroup = GetOrConnect();

            if (!_checkDue || !Monitor.TryEnter(_checkLock))
            {
                return managementGroup;
            }

            try
            {
                if (!_checkDue)
                {
                    return managementGroup;
                }

                if (!managementGroup.IsConnected)
                {
                    _logger.LogInformation("SCOM connection dropped; reconnecting as {Identity}.", _identity);
                    managementGroup.Reconnect();
                }

                _checkDue = false;
                _checkTimer?.Change(_options.ConnectionCheckInterval, Timeout.InfiniteTimeSpan);
            }
            finally
            {
                Monitor.Exit(_checkLock);
            }

            return managementGroup;
        }
    }

    /// <summary>
    /// Hand-rolled because every thread-safe <see cref="Lazy{T}"/> mode is wrong here:
    /// ExecutionAndPublication caches the failure and rethrows it for the life of the process,
    /// PublicationOnly opens two connections and drops one undisposed.
    /// </summary>
    private ManagementGroup GetOrConnect()
    {
        var connected = _managementGroup;

        if (connected is not null)
        {
            return connected;
        }

        lock (_connectLock)
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(ScomConnection));
            }

            return _managementGroup ??= Connect();
        }
    }

    private ManagementGroup Connect()
    {
        _logger.LogInformation(
            "Connecting to SCOM management server {ManagementServer} as {Identity}.",
            _options.ManagementServer,
            _identity);

        var settings = new ManagementGroupConnectionSettings(_options.ManagementServer);
        var managementGroup = new ManagementGroup(settings);

        _checkTimer = new Timer(
            _ => _checkDue = true,
            state: null,
            dueTime: _options.ConnectionCheckInterval,
            period: Timeout.InfiniteTimeSpan);

        _logger.LogInformation("Connected to management group {ManagementGroupName}.", managementGroup.Name);

        return managementGroup;
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _checkTimer?.Dispose();

        ManagementGroup? connected;

        // Under the lock, or an attempt in flight publishes a live connection after shutdown.
        lock (_connectLock)
        {
            connected = _managementGroup;
            _managementGroup = null;
        }

        if (connected is null)
        {
            return;
        }

        try
        {
            connected.Dispose();
        }
        catch (Exception ex)
        {
            // Disposing an already-broken connection commonly throws.
            _logger.LogDebug(ex, "Ignoring error while disposing the SCOM connection.");
        }
    }
}
