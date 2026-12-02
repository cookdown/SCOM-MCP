using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The events source (research R6): one read from the target, stopping at
/// <see cref="TimelineLimits.EventScanCap"/> rows.
/// </summary>
internal static class TimelineEvents
{
    public static TimelineRead Read(
        ManagementGroup group,
        Guid targetId,
        TraversalDepth depth,
        TimelineSet set,
        TimelineSpan span,
        CancellationToken token)
    {
        var text = "TimeGenerated >= '" + span.Lower + "' AND TimeGenerated <= '" + span.Upper + "'";
        var candidates = new List<TimelineCandidate>();
        var count = 0;
        var complete = true;

        using (var reader = group.OperationalData.GetMonitoringEventReader(targetId, new MonitoringEventCriteria(text), depth))
        {
            // A small buffer lets the early stop work: the first Read() fills a whole batch.
            reader.BufferSize = 250;

            while (true)
            {
                token.ThrowIfCancellationRequested();
                if (!reader.Read())
                {
                    break;
                }

                count++;
                Add(reader.GetMonitoringEvent(), set, span, candidates);

                if (count == TimelineLimits.EventScanCap)
                {
                    // One more row means the scan stopped short of the end.
                    token.ThrowIfCancellationRequested();
                    complete = !reader.Read();
                    break;
                }
            }
        }

        if (complete)
        {
            return TimelineRead.Whole(candidates);
        }

        return new TimelineRead(
            candidates.AsReadOnly(),
            null,
            false,
            "The event scan reached its cap of " + TimelineLimits.EventScanCap.ToString("N0", CultureInfo.InvariantCulture)
                + " events, so the total is unknown and the entries may not be the nearest. Ask for a narrower window.");
    }

    private static void Add(MonitoringEvent row, TimelineSet set, TimelineSpan span, List<TimelineCandidate> candidates)
    {
        if (!set.Ids.Contains(row.MonitoringObjectId))
        {
            return;
        }

        var time = AsScomUtc(row.TimeGenerated);
        if (time < span.From || time > span.To)
        {
            return;
        }

        var message = row.Description ?? string.Empty;
        var cut = false;
        if (message.Length > TimelineLimits.MaximumMessageLength)
        {
            // As story 005's CapContext: never split a surrogate pair.
            var length = TimelineLimits.MaximumMessageLength;
            if (char.IsHighSurrogate(message[length - 1]))
            {
                length--;
            }

            message = message.Substring(0, length);
            cut = true;
        }

        var entry = new TimelineEntry(
            time,
            TimelineSourceSummary.Events,
            TimelineEntry.Event,
            @object: new ObjectRef(row.MonitoringObjectId, row.MonitoringObjectDisplayName ?? string.Empty),
            number: row.Number,
            publisher: row.PublisherName,
            level: NullIfEmpty(row.Level),
            message: message,
            messageCut: cut,
            timeStored: AsScomUtc(row.TimeAdded));

        candidates.Add(new TimelineCandidate(entry, row.Id.ToString("D")));
    }
}
