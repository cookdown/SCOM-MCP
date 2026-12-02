using System;
using CookdownCommunity.Scom.Mcp.Core.Workflows;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Workflows;

/// <summary>Workflow operations on one management group connection.</summary>
public interface IWorkflowOperations : IOperations
{
    /// <summary>
    /// One monitor or rule as the console's properties show it, with its knowledge. Configuration
    /// and knowledge are read on every call and never cached. Null when no monitor or rule has this ID.
    /// </summary>
    WorkflowDetail? GetWorkflow(Guid id);
}
