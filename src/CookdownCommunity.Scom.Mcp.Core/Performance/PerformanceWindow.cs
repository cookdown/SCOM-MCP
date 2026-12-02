using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The window a <c>scom_get_performance_data</c> call read, both ends inclusive, UTC, and the
/// retention it was checked against.
/// </summary>
public sealed class PerformanceWindow
{
    /// <summary>The <c>retentionSource</c> value when SCOM's retention setting was read on this call.</summary>
    public const string Read = "read";

    /// <summary>The <c>retentionSource</c> value when it couldn't be read and <see cref="PerformanceDataLimits.AssumedRetentionDays"/> was used.</summary>
    public const string Assumed = "assumed";

    public PerformanceWindow(DateTime from, DateTime to, int retentionDays, string retentionSource, string? note = null)
    {
        From = from;
        To = to;
        RetentionDays = retentionDays;
        RetentionSource = retentionSource;
        Note = note;
    }

    /// <summary>The window's start, UTC.</summary>
    public DateTime From { get; }

    /// <summary>The window's end, UTC.</summary>
    public DateTime To { get; }

    /// <summary>The days of performance data SCOM keeps, read on this call or assumed.</summary>
    public int RetentionDays { get; }

    /// <summary><see cref="Read"/> or <see cref="Assumed"/>.</summary>
    public string RetentionSource { get; }

    /// <summary>
    /// Fixed text written by this server when the window starts more than the retention period ago,
    /// so older samples may already be groomed; null otherwise.
    /// </summary>
    public string? Note { get; }
}
