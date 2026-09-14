using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Threading;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using CookdownCommunity.Scom.Mcp.Core.Entities;

namespace CookdownCommunity.Scom.Mcp.Scom;

/// <summary>The monitored objects a search matched, and whether the limit cut it short.</summary>
public sealed class EntityMatches
{
    public IReadOnlyList<MonitoringObject> Objects { get; set; } = new List<MonitoringObject>();

    public bool Truncated { get; set; }

    public string Criteria { get; set; } = string.Empty;

    public IReadOnlyList<string> Classes { get; set; } = new List<string>();
}

/// <summary>
/// Turns the name a person would use into the monitored object the SDK needs.
/// </summary>
/// <remarks>
/// Every tool below the alert layer acts on "an object", and a model asking about one has a
/// name, not a GUID. Resolution therefore belongs in one place rather than in each tool: the
/// rules for what counts as a match, and what to do when several do, must not differ between
/// <c>scom_get_health</c> and <c>scom_get_state_changes</c> or the same phrasing would mean
/// two things.
/// <para>
/// An ambiguous name is reported rather than guessed. One display name commonly belongs to
/// several objects — a computer, its operating system and its health service all answer to
/// "SQL01" — and picking one silently would answer a different question from the one asked.
/// The candidates come back in the error, identified by their full names, which name the class
/// and so let the next call be exact.
/// </para>
/// </remarks>
public sealed class EntityResolver
{
    /// <summary>Enough to disambiguate by hand; past this the name was too vague to be worth listing.</summary>
    private const int MaxCandidates = 10;

    private static readonly int[] AllHealthStates = { 0, 1, 2, 3 };

    private readonly IScomConnection _connection;
    private readonly ILogger<EntityResolver> _logger;

    public EntityResolver(IScomConnection connection, ILogger<EntityResolver> logger)
    {
        _connection = connection;
        _logger = logger;
    }

    /// <summary>
    /// Resolves one entity from an id or a name.
    /// </summary>
    /// <exception cref="ArgumentException">
    /// Nothing matched, or more than one thing did. The message names the candidates, so it is
    /// the answer rather than a failure.
    /// </exception>
    public MonitoringObject Resolve(string entity, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(entity))
        {
            throw new ArgumentException("An entity id, display name or path is required.", nameof(entity));
        }

        var trimmed = entity.Trim();

        if (Guid.TryParse(trimmed, out var id))
        {
            try
            {
                return _connection.ManagementGroup.EntityObjects
                    .GetObject<MonitoringObject>(id, ObjectQueryOptions.Default);
            }
            catch (ObjectNotFoundException ex)
            {
                throw new ArgumentException(
                    "No monitored object has id " + id.ToString("D", CultureInfo.InvariantCulture) +
                    ". It may have been removed, or it may not be visible to this user.",
                    nameof(entity),
                    ex);
            }
        }

        // Exact first: on a management group where "SQL01" is also a substring of "SQL011",
        // an exact match is the answer and the wider search would only add noise.
        var matches = Query(EntityCriteria.NamedExactly(trimmed), managementPackClass: null, MaxCandidates + 1, cancellationToken);

        if (matches.Count == 0)
        {
            matches = Query(EntityCriteria.NameContains(trimmed), managementPackClass: null, MaxCandidates + 1, cancellationToken);
        }

        if (matches.Count == 0)
        {
            throw new ArgumentException(
                "Nothing in this management group matched '" + trimmed +
                "'. Note that results are scoped to this user's SCOM permissions, so it may exist but not be visible. " +
                "Try scom_find_objects to search more loosely.",
                nameof(entity));
        }

        if (matches.Count > 1)
        {
            throw new ArgumentException(DescribeCandidates(trimmed, matches), nameof(entity));
        }

        return matches[0];
    }

    /// <summary>Searches for monitored objects, optionally narrowed to one or more classes.</summary>
    public EntityMatches Find(
        string? nameContains,
        IReadOnlyCollection<int>? healthStates,
        bool? inMaintenanceMode,
        string? className,
        int limit,
        CancellationToken cancellationToken)
    {
        var terms = new List<string?>();

        if (!string.IsNullOrWhiteSpace(nameContains))
        {
            terms.Add(EntityCriteria.NameContains(nameContains!.Trim()));
        }

        // Always present, even when it selects everything. Two reasons: it is how "show me
        // what is unhealthy" is answered on the management server rather than here, and a
        // class-scoped query needs a non-empty expression even when the caller gave no filter.
        var states = healthStates is { Count: > 0 }
            ? healthStates.Distinct().ToArray()
            : AllHealthStates;

        terms.Add(EntityCriteria.AnyOfNumbers("HealthState", states));

        if (inMaintenanceMode.HasValue)
        {
            terms.Add(EntityCriteria.EqualBoolean("InMaintenanceMode", inMaintenanceMode.Value));
        }

        var criteria = EntityCriteria.All(terms.ToArray());
        var classes = string.IsNullOrWhiteSpace(className)
            ? new List<ManagementPackClass>()
            : ResolveClasses(className!.Trim());

        _logger.LogDebug("Searching monitored objects with criteria: {Criteria}", criteria);

        var found = new List<MonitoringObject>();
        var seen = new HashSet<Guid>();
        var truncated = false;

        if (classes.Count == 0)
        {
            found.AddRange(Query(criteria, managementPackClass: null, limit + 1, cancellationToken));
        }
        else
        {
            // One query per class, because SCOM scopes a query to a single class. An object of
            // a derived class is returned by its base class's query, so the same object can
            // arrive twice when the caller's word matched both.
            foreach (var candidate in classes)
            {
                foreach (var monitoringObject in Query(criteria, candidate, limit + 1, cancellationToken))
                {
                    if (seen.Add(monitoringObject.Id))
                    {
                        found.Add(monitoringObject);
                    }
                }

                if (found.Count > limit)
                {
                    break;
                }
            }
        }

        if (found.Count > limit)
        {
            truncated = true;
            found = found.Take(limit).ToList();
        }

        return new EntityMatches
        {
            // Sorted here rather than by SCOM, which offers no ordering: this orders the page
            // that came back, not the whole match set. When truncated is true the page itself
            // is arbitrary, which is why the health filter exists.
            Objects = found.OrderBy(TriageRank).ThenBy(o => o.DisplayName, StringComparer.OrdinalIgnoreCase).ToList(),
            Truncated = truncated,
            Criteria = criteria,
            Classes = classes.Select(c => c.DisplayName ?? c.Name ?? string.Empty).ToList(),
        };
    }

    /// <summary>Flattens a monitored object into the shape the tools return.</summary>
    public static EntityRecord ToRecord(MonitoringObject monitoringObject) =>
        new EntityRecord
        {
            Id = monitoringObject.Id,
            DisplayName = monitoringObject.DisplayName ?? monitoringObject.Name ?? string.Empty,
            Path = string.IsNullOrWhiteSpace(monitoringObject.Path) ? null : monitoringObject.Path,
            FullName = monitoringObject.FullName,
            HealthState = (EntityHealthState)(int)monitoringObject.HealthState,
            HealthStateLastModifiedUtc = SdkValues.AsUtc(monitoringObject.StateLastModified),
            InMaintenanceMode = monitoringObject.InMaintenanceMode,
            IsAvailable = monitoringObject.IsAvailable,
        };

    /// <summary>
    /// Worst first, and unknown before healthy: an object nothing has reported on is a more
    /// interesting answer to "what is wrong" than one that is demonstrably fine.
    /// </summary>
    private static int TriageRank(MonitoringObject monitoringObject)
    {
        switch ((EntityHealthState)(int)monitoringObject.HealthState)
        {
            case EntityHealthState.Error: return 0;
            case EntityHealthState.Warning: return 1;
            case EntityHealthState.Uninitialized: return 2;
            default: return 3;
        }
    }

    private List<MonitoringObject> Query(
        string criteria,
        ManagementPackClass? managementPackClass,
        int take,
        CancellationToken cancellationToken)
    {
        var managementGroup = _connection.ManagementGroup;

        // Last chance before a call that cannot be interrupted once it starts.
        cancellationToken.ThrowIfCancellationRequested();

        var reader = managementPackClass is null
            ? managementGroup.EntityObjects.GetObjectReader<MonitoringObject>(
                new MonitoringObjectGenericCriteria(criteria), ObjectQueryOptions.Default)
            : (IEnumerable<MonitoringObject>)managementGroup.EntityObjects.GetObjectReader<MonitoringObject>(
                new MonitoringObjectCriteria(criteria, managementPackClass), ObjectQueryOptions.Default);

        var results = new List<MonitoringObject>();

        // The reader streams, so stopping early stops the work rather than just the copying.
        foreach (var monitoringObject in reader)
        {
            cancellationToken.ThrowIfCancellationRequested();

            results.Add(monitoringObject);

            if (results.Count >= take)
            {
                break;
            }
        }

        return results;
    }

    private List<ManagementPackClass> ResolveClasses(string className)
    {
        var criteria = new ManagementPackClassCriteria(ClassCriteria.Named(className));
        var classes = _connection.ManagementGroup.EntityTypes.GetClasses(criteria).ToList();

        if (classes.Count == 0)
        {
            throw new ArgumentException(
                "No SCOM class matched '" + className + "'. Class names look like 'Windows Server' " +
                "or 'Microsoft.Windows.Computer'. Omit the class to search every class.",
                nameof(className));
        }

        return classes;
    }

    private static string DescribeCandidates(string entity, IReadOnlyList<MonitoringObject> candidates)
    {
        var builder = new StringBuilder()
            .Append('\'').Append(entity).Append("' matched ")
            .Append(candidates.Count >= MaxCandidates ? "more than " + MaxCandidates.ToString(CultureInfo.InvariantCulture) : candidates.Count.ToString(CultureInfo.InvariantCulture))
            .Append(" monitored objects, so it is ambiguous. One name usually belongs to several ")
            .Append("objects — a computer, its operating system and its health service all answer to the ")
            .Append("computer's name. Call again with one of these ids, or with its full name:");

        foreach (var candidate in candidates.Take(MaxCandidates))
        {
            builder
                .Append("\n  ")
                .Append(candidate.Id.ToString("D", CultureInfo.InvariantCulture))
                .Append("  ")
                .Append(candidate.FullName ?? candidate.DisplayName);
        }

        return builder.ToString();
    }
}
