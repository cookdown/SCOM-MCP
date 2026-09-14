using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Criteria;

namespace CookdownCommunity.Scom.Mcp.Core.Entities;

/// <summary>
/// Builds criteria expressions over monitored objects — the SDK's
/// <c>MonitoringObjectGenericCriteria</c> and <c>MonitoringObjectCriteria</c>.
/// </summary>
/// <remarks>
/// Same contract as <see cref="Alerts.AlertCriteria" />: the property name is chosen from
/// <see cref="AllowedProperties"/> here, never by the caller, and every value is quoted. The
/// list is the one SCOM documents as valid on any monitored object regardless of its class,
/// which is what lets the same expression be reused when a class filter narrows the query.
/// </remarks>
public static class EntityCriteria
{
    /// <summary>The properties SCOM exposes on every monitored object, whatever its class.</summary>
    public static readonly IReadOnlyCollection<string> AllowedProperties = new[]
    {
        "Id",
        "Name",
        "Path",
        "FullName",
        "DisplayName",
        "IsManaged",
        "LastModified",
        "HealthState",
        "StateLastModified",
        "IsAvailable",
        "AvailabilityLastModified",
        "InMaintenanceMode",
        "MaintenanceModeLastModified",
    };

    private static readonly HashSet<string> AllowedLookup =
        new HashSet<string>(AllowedProperties, StringComparer.OrdinalIgnoreCase);

    /// <inheritdoc cref="CriteriaExpression.Equal" />
    public static string Equal(string property, string value) =>
        CriteriaExpression.Equal(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.Contains" />
    public static string Contains(string property, string value) =>
        CriteriaExpression.Contains(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.EqualBoolean" />
    public static string EqualBoolean(string property, bool value) =>
        CriteriaExpression.EqualBoolean(Validate(property), value);

    /// <inheritdoc cref="CriteriaExpression.AnyOfNumbers" />
    public static string AnyOfNumbers(string property, IEnumerable<int> values) =>
        CriteriaExpression.AnyOfNumbers(Validate(property), values, nameof(values));

    /// <inheritdoc cref="CriteriaExpression.All" />
    public static string All(params string?[] terms) => CriteriaExpression.All(terms);

    /// <inheritdoc cref="CriteriaExpression.Any" />
    public static string Any(params string?[] terms) => CriteriaExpression.Any(terms);

    /// <summary>
    /// Matches an entity by any of the three names an operator might have to hand: the display
    /// name shown in the console, the path that disambiguates hosted objects, and the internal
    /// name, which for a Windows computer is its FQDN.
    /// </summary>
    public static string NamedExactly(string value) =>
        Any(Equal("DisplayName", value), Equal("Name", value), Equal("Path", value));

    /// <inheritdoc cref="NamedExactly" />
    public static string NameContains(string value) =>
        Any(Contains("DisplayName", value), Contains("Name", value), Contains("Path", value));

    private static string Validate(string property)
    {
        if (string.IsNullOrWhiteSpace(property))
        {
            throw new ArgumentException("A property name is required.", nameof(property));
        }

        if (!AllowedLookup.Contains(property))
        {
            throw new ArgumentException(
                "'" + property + "' is not a filterable entity property. Allowed: " +
                string.Join(", ", AllowedProperties) + ".",
                nameof(property));
        }

        return property;
    }
}
