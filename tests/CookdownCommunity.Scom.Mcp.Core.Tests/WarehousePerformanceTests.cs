using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Xunit;

namespace CookdownCommunity.Scom.Mcp.Core.Tests;

public class WarehouseReadGateTests
{
    [Fact]
    public async Task ConcurrentCalls_ReplayOneDenial_ThenRetryWhenTheIntervalExpires()
    {
        var interval = TimeSpan.FromMinutes(5);
        var elapsed = TimeSpan.Zero;
        using var gate = new WarehouseReadGate(interval, () => elapsed);
        var firstProbe = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        var attempts = 0;

        Task<int> Read(CancellationToken _) => ++attempts == 1 ? firstProbe.Task : Task.FromResult(42);

        var requests = Enumerable.Range(0, 4).Select(_ => gate.RunAsync(Read, CancellationToken.None)).ToArray();
        Assert.Equal(1, attempts);
        firstProbe.SetException(new WarehouseReadException("Permission denied.", isAccessDenied: true));

        foreach (var request in requests)
        {
            var failure = await Assert.ThrowsAsync<WarehouseReadException>(() => request);
            Assert.True(failure.IsAccessDenied);
            Assert.Equal("Permission denied.", failure.Message);
        }

        Assert.Equal(1, attempts);
        elapsed += interval - TimeSpan.FromSeconds(1);
        await Assert.ThrowsAsync<WarehouseReadException>(() => gate.RunAsync(Read, CancellationToken.None));
        Assert.Equal(1, attempts);

        elapsed += TimeSpan.FromSeconds(1);
        Assert.Equal(42, await gate.RunAsync(Read, CancellationToken.None));
        Assert.Equal(2, attempts);
    }

    [Fact]
    public async Task NonPermissionFailure_LeavesTheNextQueryEligible()
    {
        using var gate = new WarehouseReadGate(TimeSpan.FromMinutes(5));
        await Assert.ThrowsAsync<WarehouseReadException>(() => gate.RunAsync(
            _ => Task.FromException<int>(new WarehouseReadException("Warehouse query timed out.")),
            CancellationToken.None));

        Assert.Equal(10, await gate.RunAsync(_ => Task.FromResult(10), CancellationToken.None));
    }

    [Fact]
    public async Task CancellationWhileWaiting_DoesNotStartOrBlockAnotherQuery()
    {
        using var gate = new WarehouseReadGate(TimeSpan.FromMinutes(5));
        var firstProbe = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        var first = gate.RunAsync(_ => firstProbe.Task, CancellationToken.None);

        using var cancellation = new CancellationTokenSource();
        bool ran = false;
        var queued = gate.RunAsync(_ =>
        {
            ran = true;
            return Task.FromResult(10);
        }, cancellation.Token);
        await cancellation.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => queued);
        Assert.False(ran);

        firstProbe.SetResult(1);
        Assert.Equal(1, await first);
        Assert.Equal(10, await gate.RunAsync(_ => Task.FromResult(10), CancellationToken.None));
    }
}

public class WarehousePerformanceRowsTests
{
    [Fact]
    public void Truncation_KeepsNewestAcrossSeries_ThenSortsEachByTime()
    {
        var from = new DateTime(2026, 12, 1, 0, 0, 0, DateTimeKind.Utc);
        var to = from.AddHours(24);
        var rows = new[]
        {
            new WarehousePerformanceRow("Disk", "Server A", "LogicalDisk", "% Free Space", "C:", from.AddHours(8), 80),
            new WarehousePerformanceRow("Disk", "Server B", "LogicalDisk", "% Free Space", "C:", from.AddHours(6), 20),
            new WarehousePerformanceRow("Disk", "Server A", "LogicalDisk", "% Free Space", "C:", from.AddHours(4), 75),
            new WarehousePerformanceRow("Disk", "Server B", "LogicalDisk", "% Free Space", "D:", from.AddHours(2), 30),
        };

        var result = WarehousePerformanceRows.Group(rows, from, to, DataResolution.Hourly, SummaryValueType.Maximum, limit: 3);

        Assert.True(result.Truncated);
        Assert.Equal(3, result.SampleCount);
        Assert.Equal(from, result.FromUtc);
        Assert.Equal(to, result.ToUtc);
        Assert.Equal(DataResolution.Hourly, result.Resolution);
        Assert.Equal(SummaryValueType.Maximum, result.SummaryValueType);
        Assert.Collection(result.Series,
            first =>
            {
                Assert.Equal("Server A", first.EntityPath);
                Assert.Equal(new[] { 75.0, 80.0 }, first.Samples.Select(sample => sample.Value));
            },
            second =>
            {
                Assert.Equal("Server B", second.EntityPath);
                Assert.Equal(20, Assert.Single(second.Samples).Value);
            });
    }

    [Fact]
    public void EmptyRawWindow_IsSuccessfulAndHasNoAggregate()
    {
        var to = new DateTime(2026, 12, 2, 0, 0, 0, DateTimeKind.Utc);
        var result = WarehousePerformanceRows.Group([], to.AddHours(-24), to, DataResolution.Raw, SummaryValueType.Minimum, limit: 1000);

        Assert.Empty(result.Series);
        Assert.Equal(0, result.SampleCount);
        Assert.False(result.Truncated);
        Assert.Null(result.SummaryValueType);
    }
}
