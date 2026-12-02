using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Workflows;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Workflows;

/// <summary>
/// The workflow operations area. Nothing is cached, and knowledge never is (story 008 research R12).
/// </summary>
internal sealed class WorkflowOperations : BaseManagementGroupOperation, IWorkflowOperations
{
    public WorkflowOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    public WorkflowDetail? GetWorkflow(Guid id)
    {
        // The workflow read (R1, R2, R4) is unguarded: its failure is the call's error.
        var monitor = ReadMonitor(id);
        var rule = monitor is null ? ReadRule(id) : null;
        ManagementPackElement? element = (ManagementPackElement?)monitor ?? rule;
        if (element is null)
        {
            return null;
        }

        string kind;
        string? monitorType = null;
        string name, category;
        string? displayName, description;
        ManagementPackElementReference<ManagementPackClass> target;
        if (monitor is not null)
        {
            kind = AlertWorkflow.MonitorKind;
            monitorType = MonitorKind(monitor);
            name = monitor.Name;
            displayName = NullIfEmpty(monitor.DisplayName);
            description = NullIfEmpty(monitor.Description);
            category = monitor.Category.ToString();
            target = monitor.Target;
        }
        else
        {
            kind = AlertWorkflow.RuleKind;
            name = rule!.Name;
            displayName = NullIfEmpty(rule.DisplayName);
            description = NullIfEmpty(rule.Description);
            category = rule.Category.ToString();
            target = rule.Target;
        }

        var pack = ToPackRef(element.GetManagementPack());

        // Every later part is guarded (R10): a failure leaves the part out and lists it.
        var unavailable = new List<UnavailablePart>();

        ObjectClassRef? targetRef = null;
        try
        {
            var @class = Connection.Group.EntityTypes.GetClass(target.Id);
            targetRef = new ObjectClassRef(@class.Id, @class.Name, NullIfEmpty(@class.DisplayName));
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Target, ex.Message));
        }

        ParentMonitorRef? parent = null;
        if (monitor?.ParentMonitorID is not null)
        {
            try
            {
                var p = Connection.Group.Monitoring.GetMonitor(monitor.ParentMonitorID.Id);
                parent = new ParentMonitorRef(p.Id, p.Name, NullIfEmpty(p.DisplayName));
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Parent, ex.Message));
            }
        }

        IReadOnlyList<WorkflowKnowledgeArticle>? knowledge = null;
        try
        {
            knowledge = ReadKnowledge(id, unavailable);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Knowledge, ex.Message));
        }

        return new WorkflowDetail(
            id,
            kind,
            name,
            category,
            pack,
            monitorType: monitorType,
            displayName: displayName,
            description: description,
            target: targetRef,
            parent: parent,
            knowledge: knowledge,
            unavailable: unavailable.Count == 0 ? null : unavailable);
    }

    private ManagementPackMonitor? ReadMonitor(Guid id)
    {
        try
        {
            return Connection.Group.Monitoring.GetMonitor(id);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }
    }

    private ManagementPackRule? ReadRule(Guid id)
    {
        try
        {
            return Connection.Group.Monitoring.GetRule(id);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }
    }

    /// <summary>One fetch, visible articles only, the English rule, then each kept article (R5, R6).</summary>
    private IReadOnlyList<WorkflowKnowledgeArticle> ReadKnowledge(Guid id, List<UnavailablePart> unavailable)
    {
        var criteria = new ManagementPackKnowledgeArticleCriteria(string.Format(
            CultureInfo.InvariantCulture, "KnowledgeReferenceId = '{0}'", id.ToString("D", CultureInfo.InvariantCulture)));
        var visible = Connection.Group.Knowledge.GetKnowledgeArticles(criteria).Where(a => a.Visible).ToList();

        List<ManagementPackKnowledgeArticle> kept;
        var english = visible.Where(a => IsEnglish(a.LanguageCode)).ToList();
        if (english.Count > 0)
        {
            kept = english;
        }
        else
        {
            // No English: the language whose code sorts first, ordinal, matched exactly (FR-003, R6).
            var first = visible
                .Select(a => a.LanguageCode ?? string.Empty)
                .OrderBy(c => c, StringComparer.Ordinal)
                .FirstOrDefault();
            kept = first is null
                ? new List<ManagementPackKnowledgeArticle>()
                : visible.Where(a => string.Equals(a.LanguageCode ?? string.Empty, first, StringComparison.Ordinal)).ToList();
        }

        var rows = new List<(WorkflowKnowledgeArticle Article, Guid Id)>();
        foreach (var article in kept)
        {
            var language = article.LanguageCode ?? string.Empty;
            string? packName = null;
            try
            {
                var articlePack = article.GetManagementPack();
                packName = articlePack.Name;
                var packRef = ToPackRef(articlePack);

                var hasMaml = article.MamlContent is not null;
                var hasHtml = article.HtmlContent is not null;
                if (hasMaml && hasHtml)
                {
                    throw new InvalidOperationException("The article has both MAML and HTML content.");
                }

                if (!hasMaml && !hasHtml)
                {
                    throw new InvalidOperationException("The article has neither MAML nor HTML content.");
                }

                var text = hasMaml ? KnowledgeText.FromMaml(article.MamlContent!) : KnowledgeText.FromHtml(article.HtmlContent!);
                text = KnowledgeText.Cut(text, out var truncated);
                var type = packRef.Sealed ? WorkflowKnowledgeArticle.ProductType : WorkflowKnowledgeArticle.CompanyType;
                rows.Add((new WorkflowKnowledgeArticle(type, packRef, language, text, truncated), article.Id));
            }
            catch (Exception ex)
            {
                var where = packName ?? article.Id.ToString("D", CultureInfo.InvariantCulture);
                unavailable.Add(new UnavailablePart(UnavailablePart.Knowledge, where + " " + language + " article could not be read: " + ex.Message));
            }
        }

        return rows
            .OrderBy(r => r.Article.Type == WorkflowKnowledgeArticle.ProductType ? 0 : 1)
            .ThenBy(r => r.Article.ManagementPack.Name, StringComparer.Ordinal)
            .ThenBy(r => r.Article.Language, StringComparer.Ordinal)
            .ThenBy(r => r.Id.ToString("D", CultureInfo.InvariantCulture), StringComparer.Ordinal)
            .Select(r => r.Article)
            .ToList();
    }

    private static bool IsEnglish(string? languageCode) =>
        languageCode is not null && languageCode.StartsWith("EN", StringComparison.OrdinalIgnoreCase);

    private static WorkflowPackRef ToPackRef(ManagementPack pack) =>
        new WorkflowPackRef(pack.Name, pack.Version.ToString(), pack.Sealed, NullIfEmpty(pack.DisplayName));
}
