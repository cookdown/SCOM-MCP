using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Knowledge;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using AlertDetails = CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed partial class AlertOperations
{
    private const int MaximumAuditRows = 200;
    private static readonly MonitoringAlertProperty[] DetailCustomFields =
    [
        MonitoringAlertProperty.CustomField1,
        MonitoringAlertProperty.CustomField2,
        MonitoringAlertProperty.CustomField3,
        MonitoringAlertProperty.CustomField4,
        MonitoringAlertProperty.CustomField5,
        MonitoringAlertProperty.CustomField6,
        MonitoringAlertProperty.CustomField7,
        MonitoringAlertProperty.CustomField8,
        MonitoringAlertProperty.CustomField9,
        MonitoringAlertProperty.CustomField10,
    ];

    private static IReadOnlyDictionary<string, string> ReadAlertCustomFields(Func<MonitoringAlertProperty, string?> read)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        for (var index = 0; index < DetailCustomFields.Length; index++)
        {
            var value = read(DetailCustomFields[index]);
            if (value is not null)
            {
                result.Add(AlertUpdateRequest.CustomFieldName(index + 1), value);
            }
        }

        return result;
    }

    private (IReadOnlyList<AlertDetails.AlertHistoryEntry> Entries, bool Truncated)? ReadAlertAudit(Guid id,
        Dictionary<int, string> stateNames, List<UnavailablePart> unavailable, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        try
        {
            var alert = Connection.Group.OperationalData.GetMonitoringAlert(id);
            var entries = alert.GetMonitoringAlertHistory()
                .OrderByDescending(row => row.TimeModified)
                .ThenBy(row => row.Id)
                .Take(MaximumAuditRows + 1)
                .Select(row => new AlertDetails.AlertHistoryEntry(AsScomUtc(row.TimeModified), row.ModifiedBy ?? string.Empty,
                    comments: NullIfEmpty(row.Comments),
                    resolutionState: new ResolutionStateRef(row.ResolutionState, NameFromCatalogue(stateNames, row.ResolutionState)),
                    owner: NullIfEmpty(row.Owner), ticketId: NullIfEmpty(row.TicketId)))
                .ToList();
            var truncated = entries.Count > MaximumAuditRows;
            if (truncated)
            {
                entries.RemoveAt(MaximumAuditRows);
            }

            return (entries.AsReadOnly(), truncated);
        }
        catch (Exception ex) when (ex is ObjectNotFoundException or UnauthorizedAccessMonitoringException)
        {
            unavailable.Add(new UnavailablePart("history", ex.Message));
            return null;
        }
    }

    private AlertKnowledge? ReadAlertKnowledge(AlertWorkflow workflow, List<UnavailablePart> unavailable, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        ManagementPackElement? element;
        try
        {
            element = workflow.Kind == AlertWorkflow.MonitorKind
                ? (ManagementPackElement?)Connection.Group.Monitoring.GetMonitor(workflow.Id)
                : Connection.Group.Monitoring.GetRule(workflow.Id);
        }
        catch (Exception ex) when (ex is ObjectNotFoundException or UnauthorizedAccessMonitoringException)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Knowledge, ex.Message));
            return null;
        }

        if (element is null)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Knowledge, "SCOM returned no raising workflow."));
            return null;
        }

        var current = CultureInfo.CurrentUICulture;
        var english = CultureInfo.GetCultureInfo("en-US");
        var cultures = current.Equals(english) ? new[] { current } : new[] { current, english };
        foreach (var culture in cultures)
        {
            cancellationToken.ThrowIfCancellationRequested();
            try
            {
                var article = element.GetKnowledgeArticle(culture);
                var rendered = article is null ? null : KnowledgeRenderer.Render(article.MamlContent, article.HtmlContent, article.LanguageCode);
                if (rendered is not null)
                {
                    return new AlertKnowledge(rendered.Markdown, rendered.Format.ToString(), rendered.Truncated, rendered.LanguageCode);
                }
            }
            catch (ObjectNotFoundException)
            {
                // This language was not shipped by the pack.
            }
            catch (UnauthorizedAccessMonitoringException ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Knowledge, ex.Message));
                return null;
            }
        }

        return null;
    }
}
