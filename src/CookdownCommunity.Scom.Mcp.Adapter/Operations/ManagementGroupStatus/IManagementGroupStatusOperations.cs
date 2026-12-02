using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.ManagementGroupStatus;

public interface IManagementGroupStatusOperations : IOperations
{
    Core.Objects.ManagementGroupStatus Read();
}
