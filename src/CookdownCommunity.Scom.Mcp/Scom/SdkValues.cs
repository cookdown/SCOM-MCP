using System;

namespace CookdownCommunity.Scom.Mcp.Scom;

/// <summary>
/// Small conversions applied to values coming out of the SCOM SDK.
/// </summary>
/// <remarks>
/// Two problems, both of them everywhere. The SDK stores timestamps in UTC but returns them
/// with <see cref="DateTimeKind.Unspecified"/>, which serialises without a zone and reads as
/// local time at the other end. And several of its properties are typed loosely enough that
/// the same member is a string in one place and an enum in another, so they are taken as
/// <see cref="object"/> here and rendered once.
/// </remarks>
internal static class SdkValues
{
    /// <summary>Stamps the kind SCOM meant, so the value round-trips as UTC.</summary>
    public static DateTime AsUtc(DateTime value) => DateTime.SpecifyKind(value, DateTimeKind.Utc);

    /// <inheritdoc cref="AsUtc(DateTime)" />
    public static DateTime? AsUtc(DateTime? value) =>
        value.HasValue ? DateTime.SpecifyKind(value.Value, DateTimeKind.Utc) : (DateTime?)null;

    /// <summary>
    /// Renders any SDK value as text, collapsing "absent" and "blank" to null so that an empty
    /// field costs nothing in the result rather than appearing as an empty string.
    /// </summary>
    public static string? Text(object? value)
    {
        var text = value?.ToString();

        return string.IsNullOrWhiteSpace(text) ? null : text!.Trim();
    }
}
