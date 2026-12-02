using System;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>
/// One object whose maintenance flag is set, with its current maintenance window.
/// </summary>
/// <remarks>
/// <see cref="DisplayName"/> and <see cref="Path"/> are text from SCOM, returned as data. Times are
/// UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class MaintenanceObject
{
    public MaintenanceObject(
        Guid id,
        string displayName,
        MaintenanceClassRef @class,
        bool windowFound,
        string? path = null,
        DateTime? maintenanceLastModified = null,
        MaintenanceWindowInfo? window = null)
    {
        Id = id;
        DisplayName = displayName;
        Path = path;
        Class = @class;
        MaintenanceLastModified = maintenanceLastModified;
        WindowFound = windowFound;
        Window = window;
    }

    /// <summary>The monitoring object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name.</summary>
    public string DisplayName { get; }

    /// <summary>The object's path, or null when SCOM has none.</summary>
    public string? Path { get; }

    /// <summary>The object's class.</summary>
    public MaintenanceClassRef Class { get; }

    /// <summary>
    /// When the object's maintenance last changed (start, extend or stop), UTC, or null when SCOM
    /// has none. It is not when the object went into maintenance: that is the window's start time.
    /// </summary>
    public DateTime? MaintenanceLastModified { get; }

    /// <summary>False when the window ended between the scan and the window read.</summary>
    public bool WindowFound { get; }

    /// <summary>The current maintenance window, or null when <see cref="WindowFound"/> is false.</summary>
    public MaintenanceWindowInfo? Window { get; }
}
