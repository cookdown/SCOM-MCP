using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>Saved alert values and continuation positions for one alert operations area.</summary>
internal sealed class SavedAlertFinds
{
    private readonly object _gate = new();
    private readonly Dictionary<Guid, (Capture Capture, int Offset)> _continuations = new();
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

    public FindAlertPage Publish(long generation, string managementGroup, AlertSearchFilters filters,
        DateTime startedAtUtc, DateTime completedAtUtc, long startedTimestamp, List<RecentAlert> rows, int limit)
    {
        var capture = new Capture(managementGroup, filters, startedAtUtc, completedAtUtc,
            startedTimestamp, rows.ToArray());

        lock (_gate)
        {
            if (generation != _generation)
            {
                throw new FindAlertsException("capture_unavailable", "The alert cache was cleared during collection. Start a fresh query.");
            }

            CheckCaptureTime(startedTimestamp);
            var page = Page(capture, 0, limit);
            var remaining = Remaining(capture.StartedTimestamp);
            if (remaining <= TimeSpan.Zero)
            {
                Remove(capture);
                throw CaptureExpired();
            }

            if (!page.Complete)
            {
                capture.Timer = new Timer(_ => Expire(capture), null, RemainingMilliseconds(remaining), Timeout.Infinite);
            }

            return page;
        }
    }

    public FindAlertPage Resume(Guid cursor, AlertSearchFilters filters, int limit)
    {
        lock (_gate)
        {
            if (!_continuations.TryGetValue(cursor, out var position))
            {
                throw Unavailable();
            }

            var capture = position.Capture;
            if (Remaining(capture.StartedTimestamp) <= TimeSpan.Zero)
            {
                Remove(capture);
                throw Unavailable();
            }

            if (!capture.Filters.MatchesScope(filters))
            {
                throw new FindAlertsException("cursor_scope_mismatch", "The cursor belongs to different alert filters. Repeat the original filters to continue.");
            }

            return Page(capture, position.Offset, limit);
        }
    }

    public void Clear()
    {
        lock (_gate)
        {
            ++_generation;
            foreach (var capture in _continuations.Values.Select(position => position.Capture).Distinct())
            {
                capture.Timer?.Dispose();
                capture.Timer = null;
            }

            _continuations.Clear();
        }
    }

    internal static void CheckCaptureTime(long startedTimestamp)
    {
        if (Remaining(startedTimestamp) <= TimeSpan.Zero)
        {
            throw CaptureExpired();
        }
    }

    internal static TimeSpan Elapsed(long startedTimestamp)
    {
        var timestampDelta = Stopwatch.GetTimestamp() - startedTimestamp;
        return TimeSpan.FromTicks((long)(timestampDelta * ((double)TimeSpan.TicksPerSecond / Stopwatch.Frequency)));
    }

    private static TimeSpan Remaining(long startedTimestamp) => FindAlertLimits.SavedResultLifetime - Elapsed(startedTimestamp);

    private static int RemainingMilliseconds(TimeSpan remaining) => (int)Math.Ceiling(remaining.TotalMilliseconds);

    private static FindAlertsException CaptureExpired() =>
        new("capture_expired", "Collection did not finish within the saved-result lifetime. Start a fresh query.");

    private static FindAlertsException Unavailable() =>
        new("cursor_unavailable", "The cursor's saved results have expired or are unavailable.");

    private FindAlertPage Page(Capture capture, int offset, int limit)
    {
        var count = Math.Min(limit, capture.Rows.Length - offset);
        var nextOffset = offset + count;
        string? nextCursor = null;
        if (nextOffset < capture.Rows.Length)
        {
            if (!capture.Cursors.TryGetValue(nextOffset, out var key))
            {
                key = Guid.NewGuid();
                _continuations.Add(key, (capture, nextOffset));
                capture.Cursors.Add(nextOffset, key);
            }

            nextCursor = key.ToString("N");
        }

        var rows = new RecentAlert[count];
        Array.Copy(capture.Rows, offset, rows, 0, count);
        return new FindAlertPage(capture.ManagementGroup, capture.Filters.ResolutionState, capture.StartedAtUtc,
            capture.CompletedAtUtc, limit, capture.Rows.Length, nextCursor, Array.AsReadOnly(rows),
            capture.Filters.ResolutionStates.Count == 0 ? null : capture.Filters.ResolutionStates);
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
                capture.Timer.Change(RemainingMilliseconds(remaining), Timeout.Infinite);
                return;
            }

            Remove(capture);
        }
    }

    private void Remove(Capture capture)
    {
        foreach (var key in capture.Cursors.Values)
        {
            _continuations.Remove(key);
        }

        capture.Timer?.Dispose();
        capture.Timer = null;
    }

    private sealed class Capture
    {
        public Capture(string managementGroup, AlertSearchFilters filters, DateTime startedAtUtc,
            DateTime completedAtUtc, long startedTimestamp, RecentAlert[] rows)
        {
            ManagementGroup = managementGroup;
            Filters = filters;
            StartedAtUtc = startedAtUtc;
            CompletedAtUtc = completedAtUtc;
            StartedTimestamp = startedTimestamp;
            Rows = rows;
        }

        public string ManagementGroup { get; }
        public AlertSearchFilters Filters { get; }
        public DateTime StartedAtUtc { get; }
        public DateTime CompletedAtUtc { get; }
        public long StartedTimestamp { get; }
        public RecentAlert[] Rows { get; }
        public Dictionary<int, Guid> Cursors { get; } = new();
        public Timer? Timer { get; set; }
    }
}
