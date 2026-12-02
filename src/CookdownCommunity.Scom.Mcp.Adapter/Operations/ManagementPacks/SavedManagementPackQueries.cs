using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.ManagementPacks;
using CookdownCommunity.Scom.Mcp.Core.Workflows;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementPacks;

internal sealed class SavedManagementPackQueries
{
    private static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(ManagementPackLimits.SavedResultMinutes);
    private readonly object _gate = new();
    private readonly Dictionary<Guid, (Capture Capture, int Offset)> _positions = new();
    private long _generation;

    public long Generation
    {
        get
        {
            lock (_gate)
            {
                return _generation;
            }
        }
    }

    public ManagementPackPage Publish(long generation, string query, string match,
        WorkflowPackRef[] rows, int limit, long startedTimestamp)
    {
        lock (_gate)
        {
            var remaining = Remaining(startedTimestamp);
            if (generation != _generation || remaining <= TimeSpan.Zero)
            {
                throw Unavailable();
            }

            var capture = new Capture(query, match, rows, startedTimestamp);
            var page = Page(capture, query, 0, limit);
            if (page.NextCursor is not null)
            {
                capture.Timer = new Timer(_ => Expire(capture), null, Delay(remaining), Timeout.Infinite);
            }

            return page;
        }
    }

    public ManagementPackPage Resume(Guid cursor, string query, int limit)
    {
        // A cursor saved before a reconnect is not here: each connection has its own store (story 028, FR-006).
        Capture capture;
        int offset;
        lock (_gate)
        {
            if (!_positions.TryGetValue(cursor, out var position))
            {
                throw Unavailable();
            }

            (capture, offset) = position;
            CheckExpiry(capture);
            if (!string.Equals(capture.Query, query, StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidOperationException(
                    "The cursor belongs to a different query. Start a fresh query without a cursor.");
            }

            return Page(capture, query, offset, limit);
        }
    }

    public void Clear()
    {
        lock (_gate)
        {
            ++_generation;
            foreach (var capture in _positions.Values.Select(position => position.Capture).Distinct())
            {
                capture.Timer?.Dispose();
                capture.Timer = null;
            }

            _positions.Clear();
        }
    }

    private ManagementPackPage Page(Capture capture, string query, int offset, int limit)
    {
        var count = Math.Min(limit, capture.Rows.Length - offset);
        var nextOffset = offset + count;
        string? nextCursor = null;
        if (nextOffset < capture.Rows.Length)
        {
            if (!capture.Cursors.TryGetValue(nextOffset, out var token))
            {
                token = Guid.NewGuid();
                _positions.Add(token, (capture, nextOffset));
                capture.Cursors.Add(nextOffset, token);
            }

            nextCursor = ManagementPackCursor.Encode(token);
        }

        var rows = new WorkflowPackRef[count];
        Array.Copy(capture.Rows, offset, rows, 0, count);
        return new ManagementPackPage(query, capture.Match, capture.Rows.Length, Array.AsReadOnly(rows), nextCursor);
    }

    private void CheckExpiry(Capture capture)
    {
        if (Remaining(capture.StartedTimestamp) <= TimeSpan.Zero)
        {
            Remove(capture);
            throw Unavailable();
        }
    }

    private void Expire(Capture capture)
    {
        lock (_gate)
        {
            if (capture.Timer is null)
            {
                return;
            }

            var remaining = Remaining(capture.StartedTimestamp);
            if (remaining > TimeSpan.Zero)
            {
                capture.Timer.Change(Delay(remaining), Timeout.Infinite);
                return;
            }

            Remove(capture);
        }
    }

    private void Remove(Capture capture)
    {
        foreach (var token in capture.Cursors.Values)
        {
            _positions.Remove(token);
        }

        capture.Timer?.Dispose();
        capture.Timer = null;
    }

    private static TimeSpan Remaining(long startedTimestamp) => Lifetime -
        TimeSpan.FromSeconds((Stopwatch.GetTimestamp() - startedTimestamp) / (double)Stopwatch.Frequency);

    private static int Delay(TimeSpan remaining) => (int)Math.Ceiling(remaining.TotalMilliseconds);

    private static InvalidOperationException Unavailable() =>
        new("The saved management pack results have expired or are unavailable. Start a fresh query without a cursor.");

    private sealed class Capture(string query, string match, WorkflowPackRef[] rows, long startedTimestamp)
    {
        public string Query { get; } = query;
        public string Match { get; } = match;
        public WorkflowPackRef[] Rows { get; } = rows;
        public long StartedTimestamp { get; } = startedTimestamp;
        public Dictionary<int, Guid> Cursors { get; } = new();
        public Timer? Timer { get; set; }
    }
}
