using System;

namespace CookdownCommunity.Scom.Mcp.Options;

/// <summary>
/// Bound from the <c>Scom</c> section — environment variables prefixed <c>SCOM_</c>, or
/// <c>appsettings.json</c>.
/// </summary>
public sealed class ScomOptions
{
    public const string SectionName = "Scom";

    public string ManagementServer { get; set; } = "localhost";

    /// <summary>The SDK's connection can drop silently, so it is re-checked on an interval.</summary>
    public TimeSpan ConnectionCheckInterval { get; set; } = TimeSpan.FromSeconds(15);

    /// <summary>Overrides discovery through the management group.</summary>
    public string? DataWarehouseConnectionString { get; set; }

    public TimeSpan DataWarehouseQueryTimeout { get; set; } = TimeSpan.FromSeconds(60);

    /// <summary>
    /// This deployment's grooming settings, not ours to guess: reading a five-day window from
    /// a group that grooms raw data at two days returns a series starting two days ago without
    /// saying so. Defaults are SCOM's.
    /// </summary>
    public TimeSpan RawDataRetention { get; set; } = TimeSpan.FromDays(10);

    /// <inheritdoc cref="RawDataRetention" />
    public TimeSpan HourlyDataRetention { get; set; } = TimeSpan.FromDays(400);
}
