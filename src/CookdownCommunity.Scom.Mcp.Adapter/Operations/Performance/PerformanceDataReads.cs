using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Xml;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using SdkSettings = Microsoft.EnterpriseManagement.Administration.Settings;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;

/// <summary>
/// The reads of <c>scom_get_performance_data</c> (story 013 research R3 to R6): the series by ID, the
/// retention, the window's samples in chunks and the collecting rule's settings. The only place
/// that makes this story's new SDK calls. Failures propagate unless a member says otherwise: the
/// area decides what each one means.
/// </summary>
internal static class PerformanceDataReads
{
    /// <summary>The interval parameter names, in the order they are looked for (R6).</summary>
    private static readonly string[] IntervalNames = { "IntervalSeconds", "Frequency" };

    private const string SeparationName = "MaximumSampleSeparation";

    private const string ToleranceName = "Tolerance";

    private const string ToleranceTypeName = "ToleranceType";

    /// <summary>A selector that names one top-level configuration element (prototype A10).</summary>
    private static readonly Regex ConfigSelector = new Regex(@"^\$Config/([A-Za-z_][A-Za-z0-9_.-]*)\$$", RegexOptions.CultureInvariant, TimeSpan.FromSeconds(1));

    /// <summary>R3: the series by ID, or null when SCOM has none with it (<see cref="ObjectNotFoundException"/>).</summary>
    internal static MonitoringPerformanceData? ReadSeries(ManagementGroup group, Guid seriesId)
    {
        try
        {
            return group.OperationalData.GetMonitoringPerformanceDataById(seriesId);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }
    }

    /// <summary>
    /// R4 (013-Q2): the days of performance data SCOM keeps, read on every call, with
    /// <see cref="PerformanceWindow.Read"/>; any exception gives
    /// <see cref="PerformanceDataLimits.AssumedRetentionDays"/> with <see cref="PerformanceWindow.Assumed"/>.
    /// </summary>
    internal static (int Days, string Source) ReadRetention(ManagementGroup group)
    {
        try
        {
            // The SDK's settings cache is process-wide: it outlives a dropped connection and every
            // connection shares it. Refresh() reloads it and discards settings staged in this
            // process; this server stages none and runs one identity. The owner accepted this for now
            // (013-Q2), noting that the read must become per management group when the server serves
            // more than one (plan, Complexity Tracking).
            var settings = group.Administration.Settings;
            settings.Refresh();
            return (settings.GetDefaultValue(SdkSettings.ManagementGroup.PartitioningAndGroomingSettings.PerformanceDataDaysToKeep), PerformanceWindow.Read);
        }
        catch (Exception)
        {
            return (PerformanceDataLimits.AssumedRetentionDays, PerformanceWindow.Assumed);
        }
    }

    /// <summary>
    /// R5: the samples of the closed window <c>[from, to]</c>, read in consecutive chunks of at most
    /// <see cref="PerformanceDataLimits.ReadChunkHours"/> hours. Each chunk asks SCOM from its start
    /// cut to the whole second to its end cut to the whole second plus one second (C33: the SDK
    /// writes the bounds without fractions of a second), and keeps the samples in its exact span,
    /// half-open for every chunk but the last, closed for the last, so each sample is counted once.
    /// A chunk stops past <see cref="PerformanceCounterLimits.MaximumSamplesRead"/> kept samples; the
    /// first such chunk is named and the rest are still read. Every such chunk is also kept for the
    /// rollup, which clips gaps to the time outside them: the read order is not documented, so which
    /// of a capped chunk's time was read is unknown. Sorted by time, as the order is not documented.
    /// </summary>
    internal static SampleRead ReadSamples(MonitoringPerformanceData series, DateTime from, DateTime to)
    {
        var samples = new List<(DateTime Time, double? Value)>();
        var truncatedChunks = new List<PerformanceSpan>();

        var start = from;
        while (true)
        {
            var chunkEnd = start.AddHours(PerformanceDataLimits.ReadChunkHours);
            var end = chunkEnd >= to ? to : chunkEnd;
            var last = end == to;

            var kept = 0;
            using (var reader = series.GetValueReader(WholeSecond(start), WholeSecond(end).AddSeconds(1)))
            {
                // C32: the cap plus one in one batch, so a capped chunk is one round trip.
                reader.BufferSize = PerformanceCounterLimits.MaximumSamplesRead + 1;

                while (reader.Read())
                {
                    var value = reader.GetMonitoringPerformanceDataValue();
                    if (value is null)
                    {
                        break;
                    }

                    var sampled = AsScomUtc(value.TimeSampled);
                    if (sampled < start || sampled > end || (!last && sampled == end))
                    {
                        continue;
                    }

                    if (kept == PerformanceCounterLimits.MaximumSamplesRead)
                    {
                        truncatedChunks.Add(new PerformanceSpan(start, end));
                        break;
                    }

                    kept++;
                    samples.Add((sampled, value.SampleValue));
                }
            }

            if (last)
            {
                break;
            }

            start = end;
        }

        var sorted = samples.OrderBy(s => s.Time).ToList().AsReadOnly();
        return new SampleRead(sorted, truncatedChunks.AsReadOnly());
    }

    /// <summary>
    /// R6: the collecting rule's settings for the object. The rule through the SDK's configuration
    /// cache, its overrideable parameters, the pack values from the collecting module's
    /// configuration (DTD processing prohibited), its literal <c>ToleranceType</c>, then the
    /// resultant overrides, a winner taken only where <c>EffectiveOverride</c> is set. Gives the
    /// settings, or the fixed reason when the rule has no interval parameter or a value is not a
    /// literal number. Exceptions propagate.
    /// </summary>
    internal static CollectionRead ReadCollection(ManagementGroup group, PartialMonitoringObject item, Guid ruleId)
    {
        var rule = group.Monitoring.GetRule(ruleId);
        var byModule = rule.GetOverrideableParametersByModule();

        // The first module, in SCOM's order, that holds an interval parameter is the collecting module.
        ManagementPackModule? moduleKey = null;
        ManagementPackOverrideableParameter? intervalParameter = null;
        IList<ManagementPackOverrideableParameter>? moduleParameters = null;
        foreach (var entry in byModule)
        {
            foreach (var name in IntervalNames)
            {
                intervalParameter = entry.Value.FirstOrDefault(p => string.Equals(p.Name, name, StringComparison.Ordinal));
                if (intervalParameter is not null)
                {
                    break;
                }
            }

            if (intervalParameter is not null)
            {
                moduleKey = entry.Key;
                moduleParameters = entry.Value;
                break;
            }
        }

        if (intervalParameter is null || moduleKey is null || moduleParameters is null)
        {
            return new CollectionRead(null, PerformanceOperations.NoIntervalReason);
        }

        var separationParameter = moduleParameters.FirstOrDefault(p => string.Equals(p.Name, SeparationName, StringComparison.Ordinal));
        var toleranceParameter = moduleParameters.FirstOrDefault(p => string.Equals(p.Name, ToleranceName, StringComparison.Ordinal));
        var optimized = separationParameter is not null && toleranceParameter is not null;

        var configuration = ReadConfiguration(moduleKey);

        // C07: SCOM computes precedence; a parameter is overridden only where an entry has a winner.
        var set = group.Overrides.GetResultantOverrides(item, rule);
        var winners = new Dictionary<Guid, string?>();
        if (set?.ResultantConfigurationOverrides is not null)
        {
            foreach (var entry in set.ResultantConfigurationOverrides)
            {
                if (entry.Key is not null && entry.Value?.EffectiveOverride is not null)
                {
                    winners[entry.Key.Id] = entry.Value.EffectiveValue;
                }
            }
        }

        var overridden = false;

        if (!TryReadSetting(intervalParameter, configuration, winners, ref overridden, out var intervalText)
            || !int.TryParse(intervalText, NumberStyles.Integer, CultureInfo.InvariantCulture, out var intervalSeconds))
        {
            return new CollectionRead(null, NotLiteralReason(intervalParameter.Name));
        }

        if (!optimized)
        {
            return new CollectionRead(new PerformanceCollection(intervalSeconds, false, overridden), null);
        }

        if (!TryReadSetting(toleranceParameter!, configuration, winners, ref overridden, out var toleranceText)
            || !double.TryParse(toleranceText, NumberStyles.Float, CultureInfo.InvariantCulture, out var tolerance))
        {
            return new CollectionRead(null, NotLiteralReason(toleranceParameter!.Name));
        }

        if (!TryReadSetting(separationParameter!, configuration, winners, ref overridden, out var separationText)
            || !int.TryParse(separationText, NumberStyles.Integer, CultureInfo.InvariantCulture, out var separation))
        {
            return new CollectionRead(null, NotLiteralReason(separationParameter!.Name));
        }

        // ToleranceType isn't overrideable, so it is always the pack value, when it is a literal element.
        // A $...$ variable is not a literal (R6.7), so it is left out.
        var toleranceType = ElementText(configuration, ToleranceTypeName);
        if (toleranceType is not null
            && toleranceType.StartsWith("$", StringComparison.Ordinal)
            && toleranceType.EndsWith("$", StringComparison.Ordinal))
        {
            toleranceType = null;
        }

        return new CollectionRead(
            new PerformanceCollection(
                intervalSeconds,
                true,
                overridden,
                tolerance: tolerance,
                toleranceType: NullIfEmpty(toleranceType),
                maximumSampleSeparation: separation),
            null);
    }

    /// <summary>The <c>unavailable</c> reason when a parameter's value is not a literal number (R6).</summary>
    private static string NotLiteralReason(string name) =>
        string.Format(CultureInfo.InvariantCulture, PerformanceOperations.NotLiteralReasonFormat, name);

    /// <summary>
    /// The value in force for one parameter: the winning override's effective value, otherwise the
    /// text of the single top-level element its <c>$Config/&lt;Name&gt;$</c> selector names. False
    /// when neither is there.
    /// </summary>
    private static bool TryReadSetting(
        ManagementPackOverrideableParameter parameter,
        XmlElement configuration,
        IReadOnlyDictionary<Guid, string?> winners,
        ref bool overridden,
        out string? value)
    {
        if (winners.TryGetValue(parameter.Id, out var effective))
        {
            overridden = true;
            value = effective;
            return value is not null;
        }

        value = null;
        var match = ConfigSelector.Match(parameter.Selector ?? string.Empty);
        if (!match.Success)
        {
            return false;
        }

        value = ElementText(configuration, match.Groups[1].Value);
        return value is not null;
    }

    /// <summary>The text of the one top-level element with this name when it holds no child element; null otherwise.</summary>
    private static string? ElementText(XmlElement configuration, string name)
    {
        var elements = configuration.ChildNodes
            .OfType<XmlElement>()
            .Where(e => string.Equals(e.LocalName, name, StringComparison.Ordinal))
            .ToList();

        if (elements.Count != 1 || elements[0].ChildNodes.OfType<XmlElement>().Any())
        {
            return null;
        }

        return elements[0].InnerText;
    }

    /// <summary>The module's configuration, wrapped in a root element, read with DTD processing prohibited (C06).</summary>
    private static XmlElement ReadConfiguration(ManagementPackModule module)
    {
        var settings = new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Prohibit,
            XmlResolver = null,
        };

        var document = new XmlDocument { XmlResolver = null };
        using (var reader = XmlReader.Create(new StringReader("<Configuration>" + module.Configuration + "</Configuration>"), settings))
        {
            document.Load(reader);
        }

        return document.DocumentElement!;
    }

    private static DateTime WholeSecond(DateTime value) =>
        new DateTime(value.Ticks - (value.Ticks % TimeSpan.TicksPerSecond), DateTimeKind.Utc);
}

/// <summary>The window's samples sorted by time, and the chunks that stopped at their cap, in read order.</summary>
internal sealed class SampleRead
{
    public SampleRead(IReadOnlyList<(DateTime Time, double? Value)> samples, IReadOnlyList<PerformanceSpan> truncatedChunks)
    {
        Samples = samples;
        TruncatedChunks = truncatedChunks;
    }

    public IReadOnlyList<(DateTime Time, double? Value)> Samples { get; }

    /// <summary>Every chunk that stopped at its cap, earliest first; empty when none did.</summary>
    public IReadOnlyList<PerformanceSpan> TruncatedChunks { get; }

    /// <summary>The first chunk that stopped at its cap, the one the result names; null when none did.</summary>
    public PerformanceSpan? TruncatedChunk => TruncatedChunks.Count == 0 ? null : TruncatedChunks[0];
}

/// <summary>The collecting rule's settings, or the fixed reason they are unknown.</summary>
internal sealed class CollectionRead
{
    public CollectionRead(PerformanceCollection? collection, string? reason)
    {
        Collection = collection;
        Reason = reason;
    }

    public PerformanceCollection? Collection { get; }

    public string? Reason { get; }
}
