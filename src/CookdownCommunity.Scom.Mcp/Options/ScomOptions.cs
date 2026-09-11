using System;

namespace CookdownCommunity.Scom.Mcp.Options;

/// <summary>
/// Bound from environment variables named <c>SCOM_SCREAMING_SNAKE_CASE</c> — see
/// <c>Program.ScomEnvironmentVariables</c> for how that maps onto these property names.
/// </summary>
public sealed class ScomOptions
{
    public string Server { get; set; } = "localhost";

    /// <summary>The SDK's connection can drop silently, so it is re-checked on an interval.</summary>
    public TimeSpan CheckInterval { get; set; } = TimeSpan.FromSeconds(15);

    /// <summary>Overrides discovery through the management group.</summary>
    public string? DwConnectionString { get; set; }

    public TimeSpan DwTimeout { get; set; } = TimeSpan.FromSeconds(60);

    /// <summary>
    /// This deployment's grooming settings, not ours to guess: reading a five-day window from
    /// a group that grooms raw data at two days returns a series starting two days ago without
    /// saying so. Defaults are SCOM's.
    /// </summary>
    public TimeSpan RawRetention { get; set; } = TimeSpan.FromDays(10);

    /// <inheritdoc cref="RawRetention" />
    public TimeSpan HourlyRetention { get; set; } = TimeSpan.FromDays(400);
}
