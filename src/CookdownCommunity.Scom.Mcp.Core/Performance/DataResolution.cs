using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>Which aggregation level of the SCOM data warehouse to read performance data from.</summary>
public enum DataResolution
{
    /// <summary>Let <see cref="DataResolutionSelector"/> choose based on the requested window.</summary>
    Auto = 0,

    Raw = 1,

    Hourly = 2,

    Daily = 3,
}

/// <summary>Which aggregate to read when the resolution is hourly or daily.</summary>
public enum SummaryValueType
{
    Average = 0,
    Minimum = 1,
    Maximum = 2,
}

/// <summary>
/// Chooses a data warehouse aggregation level for a requested time window.
/// </summary>
/// <remarks>
/// Raw data is groomed after ~10 days, hourly after ~400, so <c>vPerfRaw</c> over a 90-day
/// window returns a partial series that silently starts partway through — the most common way
/// to read the warehouse wrongly. Prefer the finest resolution that covers the whole window.
/// </remarks>
public static class DataResolutionSelector
{
    /// <summary>Beyond this window, hourly data is preferred to raw even if raw is retained.</summary>
    public static readonly TimeSpan RawPreferenceLimit = TimeSpan.FromDays(8);

    /// <summary>Beyond this window, daily data is preferred to hourly even if hourly is retained.</summary>
    public static readonly TimeSpan HourlyPreferenceLimit = TimeSpan.FromDays(32);

    /// <summary>SCOM's default raw performance retention.</summary>
    public static readonly TimeSpan DefaultRawRetention = TimeSpan.FromDays(10);

    /// <summary>SCOM's default hourly aggregate retention.</summary>
    public static readonly TimeSpan DefaultHourlyRetention = TimeSpan.FromDays(400);

    /// <summary>An explicitly requested level is always honoured.</summary>
    public static DataResolution Select(
        DataResolution requested,
        TimeSpan lookback,
        TimeSpan? rawRetention = null,
        TimeSpan? hourlyRetention = null)
    {
        if (requested != DataResolution.Auto)
        {
            return requested;
        }

        var raw = rawRetention ?? DefaultRawRetention;
        var hourly = hourlyRetention ?? DefaultHourlyRetention;

        if (lookback > hourly || lookback > HourlyPreferenceLimit)
        {
            return DataResolution.Daily;
        }

        if (lookback > raw || lookback > RawPreferenceLimit)
        {
            return DataResolution.Hourly;
        }

        return DataResolution.Raw;
    }
}
