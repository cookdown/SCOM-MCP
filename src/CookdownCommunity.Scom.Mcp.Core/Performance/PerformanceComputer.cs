using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The computer a <c>scope: computer</c> call read, and how it was found; or, when no single
/// computer was found, only the reason, and the object is read alone.
/// </summary>
/// <remarks>The display name is text from SCOM, returned as data. The reason is fixed text written by this server.</remarks>
public sealed class PerformanceComputer
{
    /// <summary>The <c>foundBy</c> value when the object's top-level host is the computer.</summary>
    public const string Hosting = "hosting";

    /// <summary>The <c>foundBy</c> value when the computer is the one containment parent of the top-level host that is a computer.</summary>
    public const string Containment = "containment";

    public PerformanceComputer(Guid? id = null, string? displayName = null, string? foundBy = null, string? reason = null)
    {
        Id = id;
        DisplayName = displayName;
        FoundBy = foundBy;
        Reason = reason;
    }

    /// <summary>The computer's ID, or null when no single computer was found.</summary>
    public Guid? Id { get; }

    /// <summary>The computer's display name, or null when no single computer was found.</summary>
    public string? DisplayName { get; }

    /// <summary><see cref="Hosting"/> or <see cref="Containment"/>, or null when no single computer was found.</summary>
    public string? FoundBy { get; }

    /// <summary>Why no single computer was found, or null when one was.</summary>
    public string? Reason { get; }
}
