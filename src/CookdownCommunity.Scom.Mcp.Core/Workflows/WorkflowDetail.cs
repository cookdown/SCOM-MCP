using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Workflows;

/// <summary>
/// One monitor or rule as the console's properties show it: what it is, where it comes from, what
/// it targets and, for a monitor, its parent, with its product and company knowledge.
/// </summary>
/// <remarks>
/// Names, descriptions, categories, pack names, knowledge text and failure reasons are text from
/// SCOM, returned as data.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class WorkflowDetail
{
    /// <summary>The <see cref="MonitorType"/> of a unit monitor.</summary>
    public const string UnitMonitorType = "unit";

    /// <summary>The <see cref="MonitorType"/> of an aggregate monitor.</summary>
    public const string AggregateMonitorType = "aggregate";

    /// <summary>The <see cref="MonitorType"/> of a dependency monitor.</summary>
    public const string DependencyMonitorType = "dependency";

    public WorkflowDetail(
        Guid id,
        string kind,
        string name,
        string category,
        WorkflowPackRef managementPack,
        string? monitorType = null,
        string? displayName = null,
        string? description = null,
        ObjectClassRef? target = null,
        ParentMonitorRef? parent = null,
        IReadOnlyList<WorkflowKnowledgeArticle>? knowledge = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        Id = id;
        Kind = kind;
        MonitorType = monitorType;
        Name = name;
        DisplayName = displayName;
        Description = description;
        Category = category;
        ManagementPack = managementPack;
        Target = target;
        Parent = parent;
        Knowledge = knowledge;
        Unavailable = unavailable;
    }

    /// <summary>The workflow's ID.</summary>
    public Guid Id { get; }

    /// <summary><see cref="AlertWorkflow.MonitorKind"/> or <see cref="AlertWorkflow.RuleKind"/>.</summary>
    public string Kind { get; }

    /// <summary>For a monitor, <c>unit</c>, <c>aggregate</c> or <c>dependency</c>; null for a rule.</summary>
    public string? MonitorType { get; }

    /// <summary>The workflow's name.</summary>
    public string Name { get; }

    /// <summary>The workflow's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The workflow's description, or null when it has none.</summary>
    public string? Description { get; }

    /// <summary>SCOM's category name, for example <c>ConfigurationHealth</c>.</summary>
    public string Category { get; }

    /// <summary>The pack that defines the workflow.</summary>
    public WorkflowPackRef ManagementPack { get; }

    /// <summary>The class the workflow targets, or null when it could not be read.</summary>
    public ObjectClassRef? Target { get; }

    /// <summary>The monitor's parent, or null for a rule, the top of a tree, or when it could not be read.</summary>
    public ParentMonitorRef? Parent { get; }

    /// <summary>
    /// The visible articles, English ones when there are any, product before company; empty when
    /// there is none, and null when knowledge could not be read.
    /// </summary>
    public IReadOnlyList<WorkflowKnowledgeArticle>? Knowledge { get; }

    /// <summary>The parts SCOM could not read, or null when every read succeeded.</summary>
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
