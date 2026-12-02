using System;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>Coordinates warehouse queries and suppresses repeated reads after an access denial.</summary>
public sealed class WarehouseReadGate : IDisposable
{
    private readonly SemaphoreSlim _gate = new(1, 1);
    private readonly Func<TimeSpan> _elapsed;
    private readonly TimeSpan _retryInterval;
    private TimeSpan _retryAt;
    private string? _denialMessage;

    public WarehouseReadGate(TimeSpan retryInterval) : this(retryInterval, ElapsedClock())
    {
    }

    internal WarehouseReadGate(TimeSpan retryInterval, Func<TimeSpan> elapsed)
    {
        _retryInterval = retryInterval;
        _elapsed = elapsed;
    }

    /// <summary>Only one caller can probe access at a time, including after a denial expires.</summary>
    public async Task<T> RunAsync<T>(Func<CancellationToken, Task<T>> read, CancellationToken cancellationToken)
    {
        await _gate.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (_denialMessage is not null && _elapsed() < _retryAt)
            {
                throw new WarehouseReadException(_denialMessage, isAccessDenied: true);
            }

            _denialMessage = null;
            try
            {
                return await read(cancellationToken).ConfigureAwait(false);
            }
            catch (WarehouseReadException ex) when (ex.IsAccessDenied)
            {
                _retryAt = _elapsed() + _retryInterval;
                _denialMessage = ex.Message;
                throw;
            }
        }
        finally
        {
            _gate.Release();
        }
    }

    public void Dispose() => _gate.Dispose();

    private static Func<TimeSpan> ElapsedClock()
    {
        var clock = Stopwatch.StartNew();
        return () => clock.Elapsed;
    }
}
