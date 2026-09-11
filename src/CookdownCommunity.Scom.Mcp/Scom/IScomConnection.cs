using Microsoft.EnterpriseManagement;

namespace CookdownCommunity.Scom.Mcp.Scom;

/// <summary>
/// Provides the connected SCOM <see cref="ManagementGroup"/> for this process.
/// </summary>
/// <remarks>
/// Everything the SDK can do hangs off <see cref="ManagementGroup"/>, so this one accessor is
/// the whole seam. Keeping it narrow is what lets the rest of the code build away from Windows.
/// </remarks>
public interface IScomConnection
{
    /// <summary>Reconnected transparently if the link dropped.</summary>
    ManagementGroup ManagementGroup { get; }
}
