using CookdownCommunity.Scom.Mcp.Core.Configuration;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// Creates <see cref="IAuthorisedScomConnection"/> instances. Does not connect or validate:
/// both happen on the connection's first use, inside the calling tool's <c>try</c>.
/// </summary>
public sealed class AuthorisedScomConnectionFactory : IAuthorisedScomConnectionFactory
{
    public IAuthorisedScomConnection Create(ScomConnectionOptions options)
    {
        return new AuthorisedScomConnection(options);
    }
}
