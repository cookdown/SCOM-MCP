namespace CookdownCommunity.Scom.Mcp.DataWarehouse;

/// <summary>Resolves a connection string for the SCOM data warehouse database.</summary>
public interface IDataWarehouseLocator
{
    /// <exception cref="DataWarehouseNotFoundException">The warehouse could not be located.</exception>
    string GetConnectionString();
}
