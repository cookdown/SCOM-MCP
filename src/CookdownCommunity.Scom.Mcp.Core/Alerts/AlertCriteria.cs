using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Criteria;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// Builds SCOM alert criteria expressions from caller-supplied values.
/// </summary>
/// <remarks>
/// The SDK offers no parameterised form, so the only defence is to build the string here:
/// property names come from <see cref="AllowedProperties"/> and never from the caller, and
/// values always go through <see cref="CriteriaExpression.Quote"/>. The values arriving here
/// were written by a model working from prose, not chosen from a fixed UI control.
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

    /// <inheritdoc cref="CriteriaExpression.Quote" />
    public static string Quote(string value) => CriteriaExpression.Quote(value);

    /// <summary>Builds <c>(Property = 'value')</c> for an allow-listed property.</summary>
    public static string Equal(string property, string value) =>
        CriteriaExpression.Equal(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.Contains" />
    public static string Contains(string property, string value) =>
        CriteriaExpression.Contains(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.EscapeLikePattern" />
    public static string EscapeLikePattern(string value) => CriteriaExpression.EscapeLikePattern(value);

    /// <inheritdoc cref="CriteriaExpression.AnyOfNumbers" />
    public static string AnyOfNumbers(string property, IEnumerable<int> values) =>
        CriteriaExpression.AnyOfNumbers(Validate(property), values, nameof(values));

    /// <inheritdoc cref="CriteriaExpression.Between" />
    public static string Between(string property, DateTime fromUtc, DateTime toUtc) =>
        CriteriaExpression.Between(Validate(property), fromUtc, toUtc, nameof(toUtc));

    /// <inheritdoc cref="CriteriaExpression.All" />
    public static string All(params string?[] terms) => CriteriaExpression.All(terms);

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
}
