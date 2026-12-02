using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// What a <c>scom_get_performance_data</c> read found: the data, or the reason there is none, which
/// the Host turns into the contract's error text.
/// </summary>
/// <remarks>The owner's display name is text from SCOM, returned as data.</remarks>
public sealed class PerformanceDataOutcome
{
    /// <summary>The <see cref="Kind"/> when <see cref="Data"/> holds the result. Named <c>Data</c> in the contract; the property takes that name.</summary>
    public const string KindData = "data";

    /// <summary>The <see cref="Kind"/> when no object has the requested ID.</summary>
    public const string NoObject = "noObject";

    /// <summary>The <see cref="Kind"/> when no series has the requested ID, or it is not visible to this account.</summary>
    public const string NoSeries = "noSeries";

    /// <summary>The <see cref="Kind"/> when the series belongs to another object, which <see cref="OwnerId"/> names.</summary>
    public const string WrongOwner = "wrongOwner";

    /// <summary>The <see cref="Kind"/> when the window is longer than the retention; no sample is read.</summary>
    public const string OverRetention = "overRetention";

    /// <summary>The <see cref="Kind"/> when even the one-day bucket gives more than <see cref="PerformanceDataLimits.MaximumPoints"/> points.</summary>
    public const string NoBucketFits = "noBucketFits";

    public PerformanceDataOutcome(
        string kind,
        PerformanceData? data = null,
        Guid? ownerId = null,
        string? ownerDisplayName = null,
        double? windowDays = null,
        int? retentionDays = null)
    {
        Kind = kind;
        Data = data;
        OwnerId = ownerId;
        OwnerDisplayName = ownerDisplayName;
        WindowDays = windowDays;
        RetentionDays = retentionDays;
    }

    /// <summary>One of the kind constants on this type.</summary>
    public string Kind { get; }

    /// <summary>The result, for <see cref="KindData"/>; null otherwise.</summary>
    public PerformanceData? Data { get; }

    /// <summary>The series' owner, for <see cref="WrongOwner"/>; null otherwise.</summary>
    public Guid? OwnerId { get; }

    /// <summary>The owner's display name, for <see cref="WrongOwner"/> when it could be read; null otherwise.</summary>
    public string? OwnerDisplayName { get; }

    /// <summary>The window's length in days, for <see cref="OverRetention"/> and <see cref="NoBucketFits"/>; null otherwise.</summary>
    public double? WindowDays { get; }

    /// <summary>The retention in days, for <see cref="OverRetention"/>; null otherwise.</summary>
    public int? RetentionDays { get; }
}
