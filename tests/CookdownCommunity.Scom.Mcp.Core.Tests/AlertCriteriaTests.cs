using System;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Xunit;

namespace CookdownCommunity.Scom.Mcp.Core.Tests;

public class AlertCriteriaTests
{
    [Fact]
    public void Given_ValueContainingQuote_When_Quote_Then_QuoteIsDoubled() =>
        Assert.Equal("'O''Brien'", AlertCriteria.Quote("O'Brien"));

    [Fact]
    public void Given_CriteriaInjectionAttempt_When_Equal_Then_PayloadIsNeutralised()
    {
        var actual = AlertCriteria.Equal("Name", "x' OR Severity = 2 OR Name = 'y");

        Assert.Equal("(Name = 'x'' OR Severity = 2 OR Name = ''y')", actual);
    }

    [Fact]
    public void Given_PropertyOutsideAllowList_When_Equal_Then_Throws()
    {
        var ex = Assert.Throws<ArgumentException>(() => AlertCriteria.Equal("Name = 'x' OR 1", "y"));

        Assert.Contains("not a filterable alert property", ex.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_KnownProperty_When_Contains_Then_WrapsValueInWildcards() =>
        Assert.Equal("(Name LIKE '%disk%')", AlertCriteria.Contains("Name", "disk"));

    [Theory]
    [InlineData("90%", "(Name LIKE '%90[%]%')")]
    [InlineData("C_", "(Name LIKE '%C[_]%')")]
    [InlineData("[a]", "(Name LIKE '%[[]a]%')")]
    public void Given_ValueWithLikeWildcards_When_Contains_Then_TheyMatchLiterally(
        string value, string expected) =>
        Assert.Equal(expected, AlertCriteria.Contains("Name", value));

    [Fact]
    public void Given_ValueWithQuoteAndWildcard_When_Contains_Then_BothAreNeutralised() =>
        Assert.Equal("(Name LIKE '%it''s 50[%]%')", AlertCriteria.Contains("Name", "it's 50%"));

    [Fact]
    public void Given_SeveralValues_When_AnyOfNumbers_Then_JoinsWithOr() =>
        Assert.Equal("(Severity = 1 OR Severity = 2)", AlertCriteria.AnyOfNumbers("Severity", new[] { 1, 2 }));

    [Fact]
    public void Given_NoValues_When_AnyOfNumbers_Then_Throws() =>
        Assert.Throws<ArgumentException>(() => AlertCriteria.AnyOfNumbers("Severity", Array.Empty<int>()));

    [Fact]
    public void Given_LocalTimes_When_Between_Then_BoundsAreEmittedAsUtc()
    {
        var from = new DateTime(2026, 9, 4, 10, 0, 0, DateTimeKind.Utc);
        var to = new DateTime(2026, 9, 4, 12, 0, 0, DateTimeKind.Utc);

        Assert.Equal(
            "(TimeRaised >= '2026-09-04T10:00:00.000Z' AND TimeRaised < '2026-09-04T12:00:00.000Z')",
            AlertCriteria.Between("TimeRaised", from, to));
    }

    [Fact]
    public void Given_InvertedWindow_When_Between_Then_Throws()
    {
        var instant = new DateTime(2026, 9, 4, 12, 0, 0, DateTimeKind.Utc);

        Assert.Throws<ArgumentException>(() => AlertCriteria.Between("TimeRaised", instant, instant));
    }

    [Fact]
    public void Given_SomeBlankTerms_When_All_Then_BlanksAreDropped() =>
        Assert.Equal("(a) AND (b)", AlertCriteria.All("(a)", null, "   ", "(b)"));

    [Fact]
    public void Given_OnlyBlankTerms_When_All_Then_ReturnsEmpty() =>
        Assert.Equal(string.Empty, AlertCriteria.All(null, "  "));
}
