using Cookdown.Scom.Mcp.Core.Configuration;

namespace Cookdown.Scom.Mcp.Adapter.Connection;

/// <summary>Creates authorised SCOM connections from the bound connection options.</summary>
public interface IAuthorisedScomConnectionFactory
{
    IAuthorisedScomConnection Create(ScomConnectionOptions options);
}
