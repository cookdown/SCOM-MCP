using System;
using System.Collections.Generic;
using System.Globalization;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using CookdownCommunity.Scom.Mcp.Core.Knowledge;

namespace CookdownCommunity.Scom.Mcp.Scom;

/// <summary>What an alert's monitor or rule is, and what its management pack says about it.</summary>
public sealed class WorkflowKnowledge
{
    public string? WorkflowName { get; set; }

    public Guid? WorkflowId { get; set; }

    public string? ManagementPackName { get; set; }

    public KnowledgeArticle? Article { get; set; }
}

/// <summary>
/// Finds the product knowledge behind an alert.
/// </summary>
/// <remarks>
/// An alert does not carry its knowledge: it carries the id of the monitor or rule that raised
/// it, and the article hangs off that management pack element. Which id to follow depends on
/// what raised the alert — a monitor's id arrives in <c>ProblemId</c>, a rule's in
/// <c>RuleId</c> — so the two cases are genuinely different lookups.
/// <para>
/// Everything here is best-effort and returns null rather than throwing. A management pack
/// that ships no knowledge is ordinary, not an error, and an alert is still worth reading
/// without it.
/// </para>
/// </remarks>
public sealed class KnowledgeLookup
{
    private readonly IScomConnection _connection;
    private readonly ILogger<KnowledgeLookup> _logger;

    public KnowledgeLookup(IScomConnection connection, ILogger<KnowledgeLookup> logger)
    {
        _connection = connection;
        _logger = logger;
    }

    /// <summary>Describes the workflow behind an alert, optionally reading its knowledge article.</summary>
    public WorkflowKnowledge Describe(MonitoringAlert alert, bool includeKnowledge)
    {
        if (alert is null)
        {
            throw new ArgumentNullException(nameof(alert));
        }

        var result = new WorkflowKnowledge();
        var element = FindWorkflow(alert, result);

        if (element is null)
        {
            return result;
        }

        result.WorkflowName = element.DisplayName ?? element.Name;

        try
        {
            var managementPack = element.GetManagementPack();
            result.ManagementPackName = managementPack.DisplayName ?? managementPack.Name;
        }
        catch (ObjectNotFoundException ex)
        {
            _logger.LogDebug(ex, "Could not read the management pack for workflow {WorkflowId}.", result.WorkflowId);
        }

        if (includeKnowledge)
        {
            result.Article = ReadKnowledge(element);
        }

        return result;
    }

    private ManagementPackElement? FindWorkflow(MonitoringAlert alert, WorkflowKnowledge result)
    {
        var managementGroup = _connection.ManagementGroup;

        try
        {
            // ProblemId carries the monitor id, but only for a monitor alert; for a rule alert
            // it is an unrelated problem id and following it would find nothing.
            if (alert.IsMonitorAlert && alert.ProblemId != Guid.Empty)
            {
                result.WorkflowId = alert.ProblemId;
                return managementGroup.Monitoring.GetMonitor(alert.ProblemId);
            }

            if (alert.RuleId != Guid.Empty)
            {
                result.WorkflowId = alert.RuleId;
                return managementGroup.Monitoring.GetRule(alert.RuleId);
            }
        }
        catch (ObjectNotFoundException ex)
        {
            // The management pack has been removed since the alert was raised.
            _logger.LogDebug(ex, "No workflow found for alert {AlertId}.", alert.Id);
        }

        return null;
    }

    private static KnowledgeArticle? ReadKnowledge(ManagementPackElement element)
    {
        foreach (var culture in KnowledgeCultures())
        {
            try
            {
                var article = element.GetKnowledgeArticle(culture);

                if (article is null)
                {
                    continue;
                }

                var rendered = KnowledgeRenderer.Render(
                    article.MamlContent,
                    article.HtmlContent,
                    article.LanguageCode);

                if (rendered is not null)
                {
                    return rendered;
                }
            }
            catch (ObjectNotFoundException)
            {
                // No article in this language. Not worth logging: it is the common case.
            }
        }

        return null;
    }

    /// <summary>
    /// Knowledge is stored per language, and almost every management pack ships English only.
    /// So the machine's own language is tried first, and English after it — otherwise a
    /// console installed in, say, German would report that no knowledge exists at all.
    /// </summary>
    private static IEnumerable<CultureInfo> KnowledgeCultures()
    {
        var current = CultureInfo.CurrentUICulture;

        yield return current;

        if (!string.Equals(current.TwoLetterISOLanguageName, "en", StringComparison.OrdinalIgnoreCase))
        {
            yield return new CultureInfo("en-US");
        }
    }
}
