using System;

namespace CookdownCommunity.Scom.Mcp.DataWarehouse;

/// <summary>Thrown when the SCOM data warehouse cannot be located or reached.</summary>
public sealed class DataWarehouseNotFoundException : Exception
{
    public DataWarehouseNotFoundException(string message) : base(message)
    {
    }

    public DataWarehouseNotFoundException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
