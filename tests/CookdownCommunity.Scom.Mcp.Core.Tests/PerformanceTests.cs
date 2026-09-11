using System;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using CookdownCommunity.Scom.Mcp.Core.Time;
using Xunit;

namespace CookdownCommunity.Scom.Mcp.Core.Tests;

public class DataResolutionSelectorTests
{
    [Theory]
    [InlineData(1, DataResolution.Raw)]
    [InlineData(8, DataResolution.Raw)]
    [InlineData(9, DataResolution.Hourly)]
    [InlineData(32, DataResolution.Hourly)]
    [InlineData(33, DataResolution.Daily)]
    [InlineData(400, DataResolution.Daily)]
    public void Given_Lookback_When_Auto_Then_PicksFinestLevelThatCoversIt(int days, DataResolution expected) =>
        Assert.Equal(expected, DataResolutionSelector.Select(DataResolution.Auto, TimeSpan.FromDays(days)));

    [Fact]
    public void Given_ShortRawRetention_When_Auto_Then_SkipsRawEvenForRecentWindow()
    {
        var actual = DataResolutionSelector.Select(
            DataResolution.Auto,
            TimeSpan.FromDays(5),
            rawRetention: TimeSpan.FromDays(2));

        Assert.Equal(DataResolution.Hourly, actual);
    }

    [Fact]
    public void Given_ShortHourlyRetention_When_Auto_Then_FallsBackToDaily()
    {
        var actual = DataResolutionSelector.Select(
            DataResolution.Auto,
            TimeSpan.FromDays(20),
            hourlyRetention: TimeSpan.FromDays(14));

        Assert.Equal(DataResolution.Daily, actual);
    }

    [Fact]
    public void Given_ExplicitResolution_When_Select_Then_HeuristicIsNotApplied() =>
        Assert.Equal(
            DataResolution.Raw,
            DataResolutionSelector.Select(DataResolution.Raw, TimeSpan.FromDays(365)));
}

public class PerformanceQueryBuilderTests
{
    [Theory]
    [InlineData(DataResolution.Raw, "Perf.vPerfRaw")]
    [InlineData(DataResolution.Hourly, "Perf.vPerfHourly")]
    [InlineData(DataResolution.Daily, "Perf.vPerfDaily")]
    public void Given_Resolution_When_ViewFor_Then_ReturnsWarehouseView(DataResolution resolution, string expected) =>
        Assert.Equal(expected, PerformanceQueryBuilder.ViewFor(resolution));

    [Fact]
    public void Given_Auto_When_ViewFor_Then_ThrowsBecauseItMustBeResolvedFirst() =>
        Assert.Throws<ArgumentException>(() => PerformanceQueryBuilder.ViewFor(DataResolution.Auto));

    [Fact]
    public void Given_RawResolution_When_ValueColumnFor_Then_IgnoresSummaryTypeAndUsesSampleValue() =>
        Assert.Equal(
            "SampleValue",
            PerformanceQueryBuilder.ValueColumnFor(DataResolution.Raw, SummaryValueType.Maximum));

    [Theory]
    [InlineData(SummaryValueType.Average, "AverageValue")]
    [InlineData(SummaryValueType.Minimum, "MinValue")]
    [InlineData(SummaryValueType.Maximum, "MaxValue")]
    public void Given_Aggregate_When_ValueColumnFor_Then_ReturnsAggregateColumn(
        SummaryValueType summaryValueType, string expected) =>
        Assert.Equal(expected, PerformanceQueryBuilder.ValueColumnFor(DataResolution.Hourly, summaryValueType));

    [Fact]
    public void Given_AnyQuery_When_Build_Then_EveryCallerValueIsParameterised()
    {
        var sql = PerformanceQueryBuilder.Build(DataResolution.Hourly, SummaryValueType.Average);

        foreach (var parameter in new[]
                 {
                     "@limit", "@fromUtc", "@toUtc", "@counterName",
                     "@objectName", "@instanceName", "@entity",
                 })
        {
            Assert.Contains(parameter, sql, StringComparison.Ordinal);
        }

        // A string literal would mean a value was concatenated rather than parameterised.
        Assert.DoesNotContain("'", sql, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_AnyQuery_When_Build_Then_TopKeepsNewestSamplesAcrossAllSeries()
    {
        var sql = PerformanceQueryBuilder.Build(DataResolution.Raw, SummaryValueType.Average);

        // Ordering by entity would make TOP drop whole entities rather than old samples.
        Assert.Contains("ORDER BY p.DateTime DESC", sql, StringComparison.Ordinal);
        Assert.DoesNotContain("ORDER BY me.Path", sql, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_Resolution_When_Build_Then_UsesMatchingViewAndValueColumn()
    {
        var sql = PerformanceQueryBuilder.Build(DataResolution.Daily, SummaryValueType.Maximum);

        Assert.Contains("Perf.vPerfDaily", sql, StringComparison.Ordinal);
        Assert.Contains("MaxValue", sql, StringComparison.Ordinal);
        Assert.DoesNotContain("vPerfRaw", sql, StringComparison.Ordinal);
    }
}

public class ResultLimitsTests
{
    [Fact]
    public void Given_NoLimit_When_Clamp_Then_ReturnsDefault() =>
        Assert.Equal(ResultLimits.DefaultLimit, ResultLimits.Clamp(null));

    [Theory]
    [InlineData(0, 1)]
    [InlineData(-5, 1)]
    [InlineData(10, 10)]
    [InlineData(100000, ResultLimits.MaxLimit)]
    public void Given_Limit_When_Clamp_Then_ConstrainsToRange(int requested, int expected) =>
        Assert.Equal(expected, ResultLimits.Clamp(requested));

    [Fact]
    public void Given_NoLimit_When_ClampSamples_Then_ReturnsSampleDefault() =>
        Assert.Equal(ResultLimits.DefaultSampleLimit, ResultLimits.ClampSamples(null));

    [Theory]
    [InlineData(0, 1)]
    [InlineData(288, 288)]
    [InlineData(100000, ResultLimits.MaxSampleLimit)]
    public void Given_SampleCount_When_ClampSamples_Then_ConstrainsToSampleRange(int requested, int expected) =>
        Assert.Equal(expected, ResultLimits.ClampSamples(requested));

    [Fact]
    public void Given_SampleDefault_When_Compared_Then_ItFitsMoreThanADayOfOneCounter() =>
        // ~288 samples per counter per day at a five-minute interval.
        Assert.True(ResultLimits.DefaultSampleLimit > 288);
}

public class LookbackWindowTests
{
    [Fact]
    public void Given_NoValue_When_ClampOrDefault_Then_UsesDefault() =>
        Assert.Equal(24, LookbackWindow.ClampOrDefault(null, defaultHours: 24));

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void Given_NonPositiveValue_When_ClampOrDefault_Then_UsesDefault(int hours) =>
        Assert.Equal(24, LookbackWindow.ClampOrDefault(hours, defaultHours: 24));

    [Fact]
    public void Given_MaxInt_When_Clamp_Then_WindowStaysRepresentable()
    {
        var hours = LookbackWindow.Clamp(int.MaxValue);

        Assert.Equal(LookbackWindow.MaxHours, hours);

        var fromUtc = DateTime.UtcNow.AddHours(-hours);

        Assert.True(fromUtc > new DateTime(1753, 1, 1, 0, 0, 0, DateTimeKind.Utc));
    }

    [Fact]
    public void Given_ReasonableValue_When_Clamp_Then_PassesThrough() =>
        Assert.Equal(720, LookbackWindow.Clamp(720));
}
