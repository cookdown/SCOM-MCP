using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Criteria;
using CookdownCommunity.Scom.Mcp.Core.Entities;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    private const int MaximumAmbiguousCandidates = 10;

    public MonitoredObjectSearch FindObjects(string? nameContains, string? pathContains, string? className,
        IReadOnlyCollection<int>? healthStates, bool? inMaintenanceMode, bool includeDerived, int limit, CancellationToken cancellationToken)
    {
        var states = healthStates is { Count: > 0 } ? healthStates.Distinct() : new[] { 0, 1, 2, 3 };
        var criteria = EntityCriteria.All(
            string.IsNullOrWhiteSpace(nameContains) ? null : EntityCriteria.NameContains(nameContains!.Trim()),
            string.IsNullOrWhiteSpace(pathContains) ? null : EntityCriteria.Contains("Path", pathContains!.Trim()),
            EntityCriteria.AnyOfNumbers("HealthState", states),
            inMaintenanceMode is bool inMaintenance ? CriteriaExpression.Equal("InMaintenanceMode", inMaintenance.ToString()) : null);
        var classes = string.IsNullOrWhiteSpace(className) ? Array.Empty<ManagementPackClass>() : FindClasses(className!.Trim(), cancellationToken);
        var matches = new List<PartialMonitoringObject>(limit + 1);
        var seen = new HashSet<Guid>();
        var selectedClasses = new HashSet<Guid>(classes.Select(candidate => candidate.Id));

        IEnumerable<PartialMonitoringObject> ReadMatches() => classes.Length == 0
            ? QueryObjects(criteria, null, cancellationToken)
            : classes.SelectMany(candidate => QueryObjects(criteria, candidate, cancellationToken));

        foreach (var item in ReadMatches())
        {
            if ((!includeDerived && classes.Length > 0 &&
                !item.GetMostDerivedClasses().Any(candidate => selectedClasses.Contains(candidate.Id))) || !seen.Add(item.Id))
            {
                continue;
            }

            matches.Add(item);
            if (matches.Count > limit)
            {
                break;
            }
        }

        var objects = matches.Take(limit)
            .OrderBy(item => item.HealthState == HealthState.Success ? 1 : 0)
            .ThenByDescending(item => item.HealthState)
            .ThenBy(item => item.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(item => item.Id)
            .Select(ToMonitoredObjectMatch).ToArray();

        return new MonitoredObjectSearch(limit, objects, matches.Count > limit,
            classes.Select(candidate => new ObjectClassRef(candidate.Id, candidate.Name, NullIfEmpty(candidate.DisplayName))).ToArray());
    }

    private PartialMonitoringObject ResolveMonitoredObject(string entity, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var value = entity.Trim();
        if (Guid.TryParse(value, out var id))
        {
            try
            {
                return LoadExactObject(Connection.Group, id) ?? throw new InvalidOperationException($"No visible SCOM object has ID {id:D}.");
            }
            catch (ObjectNotFoundException ex)
            {
                throw new InvalidOperationException($"No visible SCOM object has ID {id:D}.", ex);
            }
        }

        var exact = EntityCriteria.Any(EntityCriteria.NamedExactly(value), EntityCriteria.Equal("FullName", value));
        var candidates = QueryObjects(exact, null, cancellationToken).Take(MaximumAmbiguousCandidates + 1).ToArray();
        if (candidates.Length == 0)
        {
            candidates = QueryObjects(EntityCriteria.NameContains(value), null, cancellationToken).Take(MaximumAmbiguousCandidates + 1).ToArray();
        }

        if (candidates.Length == 0)
        {
            throw new InvalidOperationException($"No visible SCOM object matches '{value}'. Search with scom_find_objects.");
        }

        if (candidates.Length > 1)
        {
            var references = candidates.Take(MaximumAmbiguousCandidates).Select(item => $"{item.Id:D}  {item.FullName ?? item.DisplayName}");
            var note = candidates.Length > MaximumAmbiguousCandidates ? " Narrow the list with scom_find_objects." : string.Empty;
            throw new InvalidOperationException($"'{value}' matches several SCOM objects. Use one of these object IDs.{note}\n" + string.Join("\n", references));
        }

        return candidates[0];
    }

    private ManagementPackClass[] FindClasses(string name, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var exact = CriteriaExpression.Any(ClassCriteria.Equal("Name", name), ClassCriteria.Equal("DisplayName", name));
        var classes = Connection.Group.EntityTypes.GetClasses(new ManagementPackClassCriteria(exact));
        if (classes.Count == 0)
        {
            cancellationToken.ThrowIfCancellationRequested();
            classes = Connection.Group.EntityTypes.GetClasses(new ManagementPackClassCriteria(ClassCriteria.Named(name)));
        }

        var found = classes
            .OrderBy(candidate => candidate.Name, StringComparer.Ordinal).ThenBy(candidate => candidate.Id).ToArray();
        if (found.Length == 0)
        {
            throw new InvalidOperationException($"No SCOM class matches '{name}'. Try its display name or internal name, such as Microsoft.Windows.Computer.");
        }

        return found;
    }

    private IEnumerable<PartialMonitoringObject> QueryObjects(string criteria, ManagementPackClass? @class, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var entities = Connection.Group.EntityObjects;
        if (@class is null)
        {
            var reader = entities.GetObjectReader<PartialMonitoringObject>(new MonitoringObjectGenericCriteria(criteria), new ObjectQueryOptions());
            return ReadObjects(reader, cancellationToken);
        }

        var scopedReader = entities.GetObjectReader<PartialMonitoringObject>(new MonitoringObjectCriteria(criteria, @class), new ObjectQueryOptions());
        return ReadObjects(scopedReader, cancellationToken);
    }

    private static IEnumerable<PartialMonitoringObject> ReadObjects(IEnumerable<PartialMonitoringObject> reader, CancellationToken cancellationToken)
    {
        try
        {
            foreach (var item in reader)
            {
                cancellationToken.ThrowIfCancellationRequested();
                yield return item;
            }
        }
        finally
        {
            (reader as IDisposable)?.Dispose();
        }
    }

    private static MonitoredObjectMatch ToMonitoredObjectMatch(PartialMonitoringObject item) =>
        new(item.Id, item.DisplayName ?? item.Name ?? string.Empty, NullIfEmpty(item.Path), NullIfEmpty(item.FullName),
            item.HealthState.ToString(), item.StateLastModified is DateTime modified ? AsScomUtc(modified) : null,
            item.InMaintenanceMode, item.IsAvailable);
}
