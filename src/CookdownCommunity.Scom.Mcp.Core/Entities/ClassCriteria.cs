using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Criteria;

namespace CookdownCommunity.Scom.Mcp.Core.Entities;

/// <summary>
/// Builds criteria expressions over SCOM classes — the SDK's <c>ManagementPackClassCriteria</c>.
/// </summary>
/// <remarks>
/// Same contract as <see cref="EntityCriteria"/>: the property name comes from
/// <see cref="AllowedProperties"/>, never from the caller.
/// </remarks>
public static class ClassCriteria
{
    /// <summary>Anything else is rejected, turning an injection attempt into an argument error.</summary>
    public static readonly IReadOnlyCollection<string> AllowedProperties = new[]
    {
        "Name",
        "DisplayName",
        "Description",
        "Abstract",
        "Hosted",
        "Singleton",
    };

    private static readonly HashSet<string> AllowedLookup =
        new HashSet<string>(AllowedProperties, StringComparer.OrdinalIgnoreCase);

    /// <inheritdoc cref="CriteriaExpression.Equal" />
    public static string Equal(string property, string value) =>
        CriteriaExpression.Equal(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.Contains" />
    public static string Contains(string property, string value) =>
        CriteriaExpression.Contains(Validate(property), value);

    /// <summary>
    /// Matches a class by either of the names an operator might use: the display name shown in
    /// the console ("Windows Server Operating System") or the internal name a management pack
    /// author would use ("Microsoft.Windows.Server.OperatingSystem").
    /// </summary>
    public static string Named(string value) =>
        CriteriaExpression.Any(Contains("DisplayName", value), Contains("Name", value));

    private static string Validate(string property)
    {
        if (string.IsNullOrWhiteSpace(property))
        {
            throw new ArgumentException("A property name is required.", nameof(property));
        }

        if (!AllowedLookup.Contains(property))
        {
            throw new ArgumentException(
                "'" + property + "' is not a filterable class property. Allowed: " +
                string.Join(", ", AllowedProperties) + ".",
                nameof(property));
        }

        return property;
    }
}
