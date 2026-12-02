using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Text.Json.Serialization;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Maintenance;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_list_maintenance</c>. On success every member but
/// <see cref="Error"/> is present; on failure only <see cref="Error"/> is.
/// </summary>
public sealed class MaintenanceListResult
{
    [JsonPropertyName("limit")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Limit { get; set; }

    [JsonPropertyName("total")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Total { get; set; }

    [JsonPropertyName("truncated")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Truncated { get; set; }

    [JsonPropertyName("objects")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<MaintenanceObject>? Objects { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed class MaintenanceTools
{
    private readonly IAuthorisedScomConnection _connection;

    public MaintenanceTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    // The numbers 25 and 200 repeat MaintenanceObjectList.DefaultLimit and MaximumLimit: attribute
    // text must be a compile-time string (plan, complexity tracking).
    [McpServerTool(
        Name = "scom_list_maintenance",
        Title = "List objects in maintenance",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("List objects currently in maintenance and their windows, including recursive coverage, scheduled end, reason and last setter. Filter by object name or path and see windows ending soon." + HelpTools.DetailHint)]
    public MaintenanceListResult ListMaintenance(
        CancellationToken cancellationToken,
        [Description("Optional. Most objects to return, 1 to 200. Default: 25.")] int? limit = null,
        [Description("Literal substring of the object's display name, internal name or path.")] string? nameContains = null,
        [Description("Only active windows scheduled to end in the next 1 to 87600 hours, earliest end first.")] int? endingWithinHours = null)
    {
        var limitValue = limit ?? MaintenanceObjectList.DefaultLimit;
        if (limitValue < 1 || limitValue > MaintenanceObjectList.MaximumLimit)
        {
            return new MaintenanceListResult { Error = "limit must be from 1 to " + MaintenanceObjectList.MaximumLimit + "." };
        }

        if (endingWithinHours is < 1 or > AlertSearchFilters.MaximumLookbackHours)
        {
            return new MaintenanceListResult { Error = "endingWithinHours must be from 1 to 87600." };
        }

        try
        {
            var list = _connection.UseManagementGroup(c => c.Maintenance.GetObjectsInMaintenance(limitValue, nameContains,
                endingWithinHours, cancellationToken));

            return new MaintenanceListResult
            {
                Limit = list.Limit,
                Total = list.Total,
                Truncated = list.Truncated,
                Objects = list.Objects,
            };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new MaintenanceListResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return new MaintenanceListResult { Error = ex.Message };
        }
    }
}
