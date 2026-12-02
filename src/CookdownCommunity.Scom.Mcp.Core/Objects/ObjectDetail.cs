using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>
/// One monitored object as the console's object view shows it: who it is, its health now, whether
/// it is available, its maintenance state and its latest top-level health changes.
/// </summary>
/// <remarks>
/// Names, paths, comments, monitor names and failure reasons are text from SCOM, returned as data.
/// Times are UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class ObjectDetail
{
    public ObjectDetail(
        Guid id,
        string displayName,
        bool isAvailable,
        ObjectHealth health,
        ObjectMaintenance maintenance,
        string? name = null,
        string? path = null,
        string? fullName = null,
        IReadOnlyList<ObjectClassRef>? classes = null,
        ObjectRef? host = null,
        ObjectHistory? history = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        Id = id;
        DisplayName = displayName;
        Name = name;
        Path = path;
        FullName = fullName;
        Classes = classes;
        Host = host;
        IsAvailable = isAvailable;
        Health = health;
        Maintenance = maintenance;
        History = history;
        Unavailable = unavailable;
    }

    /// <summary>The object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name.</summary>
    public string DisplayName { get; }

    /// <summary>The object's name, or null when SCOM has none.</summary>
    public string? Name { get; }

    /// <summary>The object's path, or null when SCOM has none (an unhosted object).</summary>
    public string? Path { get; }

    /// <summary>The object's full name, or null when SCOM has none.</summary>
    public string? FullName { get; }

    /// <summary>The object's most-derived classes, ordered by name, or null when they could not be read.</summary>
    public IReadOnlyList<ObjectClassRef>? Classes { get; }

    /// <summary>The object that directly hosts this one, or null when nothing hosts it or it could not be read.</summary>
    public ObjectRef? Host { get; }

    /// <summary>Whether SCOM reports the object as available.</summary>
    public bool IsAvailable { get; }

    /// <summary>The object's health now.</summary>
    public ObjectHealth Health { get; }

    /// <summary>The object's maintenance state.</summary>
    public ObjectMaintenance Maintenance { get; }

    /// <summary>The top monitor's latest health changes, or null when they could not be read.</summary>
    public ObjectHistory? History { get; }

    /// <summary>The parts SCOM could not read, or null when every read succeeded.</summary>
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
