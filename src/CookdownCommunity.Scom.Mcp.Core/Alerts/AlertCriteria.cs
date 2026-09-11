using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// Builds SCOM alert criteria expressions from caller-supplied values.
/// </summary>
/// <remarks>
/// The SDK offers no parameterised form, so the only defence is to build the string here:
/// property names come from <see cref="AllowedProperties"/> and never from the caller, and
/// values always go through <see cref="Quote"/>. The values arriving here were written by a
/// model working from prose, not chosen from a fixed UI control.
/// </remarks>
public static class AlertCriteria
{
    /// <summary>Anything else is rejected, turning an injection attempt into an argument error.</summary>
    public static readonly IReadOnlyCollection<string> AllowedProperties = new[]
    {
        "Name",
        "Description",
        "Severity",
        "Priority",
        "ResolutionState",
        "Owner",
        "Category",
        "MonitoringObjectDisplayName",
        "MonitoringObjectPath",
        "PrincipalName",
        "IsMonitorAlert",
        "TimeRaised",
        "LastModified",
    };

    private static readonly HashSet<string> AllowedLookup =
        new HashSet<string>(AllowedProperties, StringComparer.OrdinalIgnoreCase);

    /// <summary>Escapes and quotes a value for inclusion in a criteria expression.</summary>
    public static string Quote(string value)
    {
        if (value is null)
        {
            throw new ArgumentNullException(nameof(value));
        }

        return "'" + value.Replace("'", "''") + "'";
    }

    /// <summary>Builds <c>(Property = 'value')</c> for an allow-listed property.</summary>
    public static string Equal(string property, string value) =>
        "(" + Validate(property) + " = " + Quote(value) + ")";

    /// <summary>
    /// Builds <c>(Property LIKE '%value%')</c>. The wildcards are ours, not the caller's.
    /// </summary>
    public static string Contains(string property, string value) =>
        "(" + Validate(property) + " LIKE " + Quote("%" + EscapeLikePattern(value) + "%") + ")";

    /// <summary>
    /// Quoting is not enough: criteria become a SQL <c>LIKE</c>, so "90%" would match every
    /// alert containing "90". Brackets rather than an <c>ESCAPE</c> clause, which the criteria
    /// language does not accept; the left bracket goes first or it escapes its own additions.
    /// </summary>
    public static string EscapeLikePattern(string value)
    {
        if (value is null)
        {
            throw new ArgumentNullException(nameof(value));
        }

        return value
            .Replace("[", "[[]")
            .Replace("%", "[%]")
            .Replace("_", "[_]");
    }

    /// <summary>Builds <c>(Property = 0 OR Property = 1)</c> for a set of numeric values.</summary>
    public static string AnyOfNumbers(string property, IEnumerable<int> values)
    {
        var name = Validate(property);
        var terms = values
            .Select(v => name + " = " + v.ToString(CultureInfo.InvariantCulture))
            .ToList();

        if (terms.Count == 0)
        {
            throw new ArgumentException("At least one value is required.", nameof(values));
        }

        return "(" + string.Join(" OR ", terms) + ")";
    }

    /// <summary>Half-open. SCOM stores alert timestamps in UTC, so both bounds are converted.</summary>
    public static string Between(string property, DateTime fromUtc, DateTime toUtc)
    {
        var name = Validate(property);

        if (toUtc <= fromUtc)
        {
            throw new ArgumentException("The end of the window must be after the start.", nameof(toUtc));
        }

        return "(" + name + " >= " + Literal(fromUtc) + " AND " + name + " < " + Literal(toUtc) + ")";
    }

    /// <summary>Combines terms with <c>AND</c>, ignoring any that are null or blank.</summary>
    public static string All(params string?[] terms)
    {
        var present = terms
            .Where(t => !string.IsNullOrWhiteSpace(t))
            .Select(t => t!)
            .ToList();

        return present.Count == 0 ? string.Empty : string.Join(" AND ", present);
    }

    private static string Validate(string property)
    {
        if (string.IsNullOrWhiteSpace(property))
        {
            throw new ArgumentException("A property name is required.", nameof(property));
        }

        if (!AllowedLookup.Contains(property))
        {
            throw new ArgumentException(
                "'" + property + "' is not a filterable alert property. Allowed: " +
                string.Join(", ", AllowedProperties) + ".",
                nameof(property));
        }

        return property;
    }

    private static string Literal(DateTime value) =>
        Quote(value.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", CultureInfo.InvariantCulture));
}
