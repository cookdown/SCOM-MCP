using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>An actionable failure to read performance history from the data warehouse.</summary>
public sealed class WarehouseReadException : Exception
{
    public WarehouseReadException(string message, bool isAccessDenied = false, Exception? innerException = null)
        : base(message, innerException)
    {
        IsAccessDenied = isAccessDenied;
    }

    /// <summary>Whether further attempts should wait for the access-denial retry interval.</summary>
    public bool IsAccessDenied { get; }
}
