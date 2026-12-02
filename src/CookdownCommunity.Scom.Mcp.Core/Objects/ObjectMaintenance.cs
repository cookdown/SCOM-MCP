using CookdownCommunity.Scom.Mcp.Core.Maintenance;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>An object's maintenance state.</summary>
public sealed class ObjectMaintenance
{
    public ObjectMaintenance(bool inMaintenance, MaintenanceWindowInfo? window = null)
    {
        InMaintenance = inMaintenance;
        Window = window;
    }

    /// <summary>Whether the object's maintenance flag is set.</summary>
    public bool InMaintenance { get; }

    /// <summary>
    /// The current maintenance window, in the same shape <c>scom_list_maintenance</c> returns, or
    /// null when the object is not in maintenance, SCOM has no current window, or it could not be
    /// read. When several windows overlap, SCOM returns only the first.
    /// </summary>
    public MaintenanceWindowInfo? Window { get; }
}
