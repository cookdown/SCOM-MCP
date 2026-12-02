using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.Caching;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed class SavedInventories
{
    private readonly object _gate = new();
    private MemoryCache? _positions;
    private int _generation;

    public int Generation
    {
        get { lock (_gate) { return _generation; } }
    }

    public InventoryPage Publish(int generation, Capture capture, int limit)
    {
        lock (_gate)
        {
            if (generation != _generation)
            {
                throw new InvalidOperationException("The inventory cache was cleared during discovery. Start a fresh search.");
            }

            return Page(capture, 0, limit);
        }
    }

    public InventoryPage Resume(Guid cursor, InventoryCriteria criteria, int limit)
    {
        lock (_gate)
        {
            if (_positions?.Get(cursor.ToString("N")) is not Position position)
            {
                throw new InvalidOperationException("The inventory cursor expired or is unavailable. Start a fresh search without cursor.");
            }

            if (!position.Capture.Criteria.SameSearch(criteria))
            {
                throw new InvalidOperationException("The inventory cursor has different search criteria. Keep the same query, match, type and root, or start a fresh search.");
            }

            return Page(position.Capture, position.Offset, limit);
        }
    }

    public void Clear()
    {
        lock (_gate)
        {
            _generation++;
            _positions?.Dispose();
            _positions = null;
        }
    }

    private InventoryPage Page(Capture capture, int offset, int limit)
    {
        var age = TimeSpan.FromSeconds((Stopwatch.GetTimestamp() - capture.StartedTimestamp) / (double)Stopwatch.Frequency);
        if (age >= MonitoringInventoryLimits.CaptureLifetime)
        {
            throw new InvalidOperationException("The inventory capture expired. Start a fresh search without cursor.");
        }

        var count = Math.Min(limit, capture.Rows.Length - offset);
        var next = offset + count;
        string? nextCursor = null;
        if (next < capture.Rows.Length)
        {
            if (!capture.Cursors.TryGetValue(next, out nextCursor))
            {
                nextCursor = Guid.NewGuid().ToString("N");
                capture.Cursors.Add(next, nextCursor);
            }

            _positions ??= new MemoryCache("MonitoringInventoryPositions");
            _positions.Set(nextCursor, new Position(capture, next),
                DateTimeOffset.UtcNow.Add(MonitoringInventoryLimits.CaptureLifetime - age));
        }

        var groups = capture.Rows.Skip(offset).Take(count)
            .GroupBy(row => row.Role, StringComparer.Ordinal)
            .Select(group => new InventoryRoleGroup(group.Key, Array.AsReadOnly(group.ToArray())))
            .ToArray();
        return new InventoryPage(capture.ManagementGroup, capture.Criteria, capture.Root,
            capture.StartedAtUtc, capture.CompletedAtUtc, limit, count, capture.Rows.Length,
            nextCursor, capture.Coverage, Array.AsReadOnly(groups));
    }

    private sealed class Position(Capture capture, int offset)
    {
        public Capture Capture { get; } = capture;
        public int Offset { get; } = offset;
    }

    internal sealed class Capture(string managementGroup, InventoryCriteria criteria, InventoryRoot? root,
        DateTime startedAtUtc, DateTime completedAtUtc, long startedTimestamp,
        InventoryCoverage coverage, InventoryRow[] rows)
    {
        public string ManagementGroup { get; } = managementGroup;
        public InventoryCriteria Criteria { get; } = criteria;
        public InventoryRoot? Root { get; } = root;
        public DateTime StartedAtUtc { get; } = startedAtUtc;
        public DateTime CompletedAtUtc { get; } = completedAtUtc;
        public long StartedTimestamp { get; } = startedTimestamp;
        public InventoryCoverage Coverage { get; } = coverage;
        public InventoryRow[] Rows { get; } = rows;
        public Dictionary<int, string> Cursors { get; } = new();
    }
}
