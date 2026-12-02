using Cookdown.Scom.Mcp.Core.Objects;

namespace Cookdown.Scom.Mcp.Adapter.Operations.ManagementGroupStatus;

public interface IManagementGroupStatusOperations : IOperations
{
    Core.Objects.ManagementGroupStatus Read();
}
