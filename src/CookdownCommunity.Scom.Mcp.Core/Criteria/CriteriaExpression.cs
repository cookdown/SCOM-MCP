using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace CookdownCommunity.Scom.Mcp.Core.Criteria;

/// <summary>
/// The primitives every SCOM criteria expression is built from.
/// </summary>
/// <remarks>
/// Property names arrive here already validated against the allow-list of whichever criteria
/// type is being built — see <c>AlertCriteria</c> and <c>EntityCriteria</c>. This type holds
/// only the escaping and shaping, which is identical across them; the SDK offers no
/// parameterised form, so getting that escaping right in one place is the whole defence.
/// </remarks>
public static class CriteriaExpression
{
    /// <summary>Escapes and quotes a value for inclusion in a criteria expression.</summary>
    public static string Quote(string value)
    {
        if (value is null)
        {
            throw new ArgumentNullException(nameof(value));
        }

        return "'" + value.Replace("'", "''") + "'";
    }

    /// <summary>
    /// Quoting is not enough: criteria become a SQL <c>LIKE</c>, so "90%" would match every
    /// name containing "90". Brackets rather than an <c>ESCAPE</c> clause, which the criteria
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

    /// <summary>Builds <c>(Property = 'value')</c>.</summary>
    public static string Equal(string property, string value) =>
        "(" + property + " = " + Quote(value) + ")";

    /// <summary>Builds <c>(Property = 1)</c> or <c>(Property = 0)</c>. Criteria carry bits, not keywords.</summary>
    public static string EqualBoolean(string property, bool value) =>
        "(" + property + " = " + (value ? "1" : "0") + ")";

    /// <summary>Builds <c>(Property LIKE '%value%')</c>. The wildcards are ours, not the caller's.</summary>
    public static string Contains(string property, string value) =>
        "(" + property + " LIKE " + Quote("%" + EscapeLikePattern(value) + "%") + ")";

    /// <summary>Builds <c>(Property = 0 OR Property = 1)</c> for a set of numeric values.</summary>
    public static string AnyOfNumbers(string property, IEnumerable<int> values, string parameterName)
    {
        var terms = values
            .Select(v => property + " = " + v.ToString(CultureInfo.InvariantCulture))
            .ToList();

        if (terms.Count == 0)
        {
            throw new ArgumentException("At least one value is required.", parameterName);
        }

        return "(" + string.Join(" OR ", terms) + ")";
    }

    /// <summary>Half-open. SCOM stores these timestamps in UTC, so both bounds are converted.</summary>
    public static string Between(string property, DateTime fromUtc, DateTime toUtc, string parameterName)
    {
        if (toUtc <= fromUtc)
        {
            throw new ArgumentException("The end of the window must be after the start.", parameterName);
        }

        return "(" + property + " >= " + Literal(fromUtc) + " AND " + property + " < " + Literal(toUtc) + ")";
    }

    /// <summary>Combines terms with <c>AND</c>, ignoring any that are null or blank.</summary>
    public static string All(params string?[] terms) => Join(" AND ", terms);

    /// <summary>Combines terms with <c>OR</c>, ignoring any that are null or blank.</summary>
    public static string Any(params string?[] terms)
    {
        var joined = Join(" OR ", terms);

        // Parenthesised so an OR group survives being ANDed with anything else.
        return joined.Length == 0 ? joined : "(" + joined + ")";
    }

    /// <summary>Formats a timestamp the way the criteria language expects it.</summary>
    public static string Literal(DateTime value) =>
        Quote(value.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ", CultureInfo.InvariantCulture));

    private static string Join(string separator, string?[] terms)
    {
        var present = terms
            .Where(t => !string.IsNullOrWhiteSpace(t))
            .Select(t => t!)
            .ToList();

        return present.Count == 0 ? string.Empty : string.Join(separator, present);
    }
}
