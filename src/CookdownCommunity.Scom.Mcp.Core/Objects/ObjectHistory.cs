using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>
/// The latest retained health changes of an object's top monitor, newest first.
/// <see cref="Truncated"/> is true exactly when SCOM holds more than <see cref="Changes"/>.
/// </summary>
public sealed class ObjectHistory
{
    /// <summary>
    /// The one definition of the default <c>historyLimit</c> (owner's value, product policy). The
    /// number also appears as literal text in <c>scom_get_object</c>'s tool and
    /// <c>historyLimit</c> descriptions in <c>ObjectTools.cs</c>, which must be kept equal.
    /// </summary>
    public const int DefaultLimit = 10;

    /// <summary>
    /// The one definition of the maximum <c>historyLimit</c> (owner's value, product policy). The
    /// number also appears as literal text in <c>scom_get_object</c>'s tool and
    /// <c>historyLimit</c> descriptions in <c>ObjectTools.cs</c>, which must be kept equal.
    /// </summary>
    public const int MaximumLimit = 50;

    public ObjectHistory(MonitorRef monitor, IReadOnlyList<HealthChange> changes, bool truncated)
    {
        Monitor = monitor;
        Changes = changes;
        Truncated = truncated;
    }

    /// <summary>The monitor the changes belong to, normally <c>System.Health.EntityState</c>.</summary>
    public MonitorRef Monitor { get; }

    /// <summary>At most the limit asked for, newest first; empty when none are retained.</summary>
    public IReadOnlyList<HealthChange> Changes { get; }

    /// <summary>Whether SCOM holds more changes than were returned.</summary>
    public bool Truncated { get; }
}
