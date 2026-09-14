using System;
using CookdownCommunity.Scom.Mcp.Core.Entities;
using Xunit;

namespace CookdownCommunity.Scom.Mcp.Core.Tests;

public class EntityCriteriaTests
{
    [Fact]
    public void Given_PropertyOutsideAllowList_When_Equal_Then_Throws()
    {
        var ex = Assert.Throws<ArgumentException>(() => EntityCriteria.Equal("Severity", "x"));

        Assert.Contains("not a filterable entity property", ex.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_CriteriaInjectionAttempt_When_Equal_Then_PayloadIsNeutralised() =>
        Assert.Equal(
            "(DisplayName = 'x'' OR HealthState = 3 OR DisplayName = ''y')",
            EntityCriteria.Equal("DisplayName", "x' OR HealthState = 3 OR DisplayName = 'y"));

    [Fact]
    public void Given_ValueWithLikeWildcards_When_Contains_Then_TheyMatchLiterally() =>
        Assert.Equal("(Path LIKE '%C[_]drive%')", EntityCriteria.Contains("Path", "C_drive"));

    [Theory]
    [InlineData(true, "(InMaintenanceMode = 1)")]
    [InlineData(false, "(InMaintenanceMode = 0)")]
    public void Given_Boolean_When_EqualBoolean_Then_EmitsABit(bool value, string expected) =>
        Assert.Equal(expected, EntityCriteria.EqualBoolean("InMaintenanceMode", value));

    [Fact]
    public void Given_AName_When_NamedExactly_Then_AllThreeNamePropertiesAreTried() =>
        Assert.Equal(
            "((DisplayName = 'SQL01') OR (Name = 'SQL01') OR (Path = 'SQL01'))",
            EntityCriteria.NamedExactly("SQL01"));

    [Fact]
    public void Given_AName_When_NameContains_Then_AllThreeNamePropertiesAreTried() =>
        Assert.Equal(
            "((DisplayName LIKE '%SQL%') OR (Name LIKE '%SQL%') OR (Path LIKE '%SQL%'))",
            EntityCriteria.NameContains("SQL"));

    /// <summary>The OR group must survive being combined, or it would widen the whole query.</summary>
    [Fact]
    public void Given_AnOrGroup_When_CombinedWithAll_Then_TheGroupStaysParenthesised() =>
        Assert.Equal(
            "((DisplayName = 'SQL01') OR (Name = 'SQL01') OR (Path = 'SQL01')) AND (InMaintenanceMode = 1)",
            EntityCriteria.All(
                EntityCriteria.NamedExactly("SQL01"),
                EntityCriteria.EqualBoolean("InMaintenanceMode", true)));

    [Fact]
    public void Given_SeveralHealthStates_When_AnyOfNumbers_Then_JoinsWithOr() =>
        Assert.Equal(
            "(HealthState = 2 OR HealthState = 3)",
            EntityCriteria.AnyOfNumbers("HealthState", new[] { 2, 3 }));

    [Fact]
    public void Given_NoTerms_When_All_Then_ReturnsEmpty() =>
        Assert.Equal(string.Empty, EntityCriteria.All(null, string.Empty, "  "));
}
