using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    private readonly SavedInventories _savedInventories = new();

    public InventoryPage FindMonitoringInventory(InventoryCriteria criteria, int limit, Guid? cursor)
    {
        if (limit is < MonitoringInventoryLimits.Minimum or > MonitoringInventoryLimits.Maximum)
        {
            throw new ArgumentOutOfRangeException(nameof(limit));
        }

        if (cursor.HasValue)
        {
            return _savedInventories.Resume(cursor.Value, criteria, limit);
        }

        var generation = _savedInventories.Generation;
        var capture = new InventoryDiscovery(Connection.Group, criteria).Read();
        return _savedInventories.Publish(generation, capture, limit);
    }

    private sealed class InventoryDiscovery(ManagementGroup group, InventoryCriteria criteria)
    {
        private const int RelationshipReadLimit = 50;
        private const int RelationshipDeadlineSeconds = 30;
        private const int ExamineLimit = 5000;

        private const string Entity = "System.Entity";
        private const string Windows = "Microsoft.Windows.Server.Computer";
        private const string Unix = "Microsoft.Unix.Computer";
        private const string Linux = "Microsoft.Linux.Computer";
        private const string WindowsDisk = "Microsoft.Windows.Server.LogicalDisk";
        private const string UnixDisk = "Microsoft.Unix.LogicalDisk";
        private const string IisSite = "Microsoft.Windows.InternetInformationServices.WebSite";
        private const string SqlDatabase = "Microsoft.SQLServer.Windows.Database";
        private const string SqlContainment = "Microsoft.SQLServer.Windows.ServerComputerContainsDBEngine";

        private readonly DateTime _startedAt = DateTime.UtcNow;
        private readonly long _startedTimestamp = Stopwatch.GetTimestamp();
        private readonly Dictionary<Guid, InventoryRow> _rows = new();
        private readonly List<InventoryFamily> _families = new();
        private readonly List<InventoryIssue> _issues = new();
        private readonly Dictionary<Guid, HashSet<string>> _ancestry = new();
        private readonly Dictionary<Guid, ManagementPackRelationship> _relationships = new();
        private string? _scopedStatus;
        private int _examined;

        public SavedInventories.Capture Read()
        {
            PartialMonitoringObject? root = null;
            if (criteria.WithinObjectId is Guid id)
            {
                try
                {
                    root = LoadExactObject(group, id);
                }
                catch (Exception ex)
                {
                    throw new InvalidOperationException($"Could not resolve inventory root {id:D}. {ex.Message}", ex);
                }
            }

            foreach (var (name, className) in SelectFamilies())
            {
                ReadFamily(name, className, root is null);
            }

            InventoryRoot? selectedRoot = null;
            if (root is not null)
            {
                selectedRoot = new InventoryRoot(root.Id, root.DisplayName ?? root.Id.ToString("D"), root.FullName);
                Walk(root.Id);
            }

            var rows = _rows.Values.OrderBy(row => row.Role, StringComparer.Ordinal)
                .ThenBy(row => row.QualifiedName ?? row.DisplayName, StringComparer.OrdinalIgnoreCase)
                .ThenBy(row => row.Id)
                .ToArray();
            return new SavedInventories.Capture(group.Name, criteria, selectedRoot, _startedAt, DateTime.UtcNow,
                _startedTimestamp, BuildCoverage(), rows);
        }

        private InventoryCoverage BuildCoverage()
        {
            // An unexplored part of this root can contain any installed family, even when its class lookup succeeded.
            var families = _families.Select(family => family.Status == "searched" && _scopedStatus is string status
                ? new InventoryFamily(family.Name, family.ClassName, status)
                : family).ToArray();
            return new InventoryCoverage(Array.AsReadOnly(families), _issues.AsReadOnly());
        }

        private IEnumerable<(string Name, string ClassName)> SelectFamilies()
        {
            if (criteria.Type == "any")
            {
                yield return ("all monitored classes", Entity);
            }

            if (criteria.Type is "server" or "any")
            {
                yield return ("windows", Windows);
                yield return ("unix", Unix);
                yield return ("linux", Linux);
            }

            if (criteria.Type is "disk" or "any")
            {
                yield return ("windows disks", WindowsDisk);
                yield return ("unix filesystems", UnixDisk);
            }

            if (criteria.Type is "iisSite" or "any")
            {
                yield return ("iis sites", IisSite);
            }

            if (criteria.Type is "database" or "any")
            {
                yield return ("sql server databases", SqlDatabase);
            }
        }

        private void ReadFamily(string name, string className, bool readObjects)
        {
            // The all-entity reader includes every family. The UNIX reader includes Linux.
            readObjects &= criteria.Type == "any" ? className == Entity : className != Linux;
            var status = "searched";
            try
            {
                var candidateClass = group.EntityTypes.GetClasses(
                    new ManagementPackClassCriteria($"Name = '{className}'")).SingleOrDefault();
                if (candidateClass is null)
                {
                    status = "absent";
                }
                else if (readObjects)
                {
                    foreach (var item in group.EntityObjects.GetObjectReader<PartialMonitoringObject>(
                        candidateClass, new ObjectQueryOptions()))
                    {
                        if (_examined == ExamineLimit)
                        {
                            status = "cut";
                            _issues.Add(new InventoryIssue(name, null, "Inventory candidate limit reached."));
                            break;
                        }

                        _examined++;
                        Project(item, null);
                    }
                }
                else if (criteria.WithinObjectId is null)
                {
                    var sourceClass = criteria.Type == "any" ? Entity : Unix;
                    status = _families.Single(family => family.ClassName == sourceClass).Status;
                }
            }
            catch (Exception ex)
            {
                status = "unreadable";
                _issues.Add(new InventoryIssue(name, null, ex.Message));
            }

            _families.Add(new InventoryFamily(name, className, status));
        }

        private void Walk(Guid rootId)
        {
            var classes = ReadRelationshipClasses(rootId);
            if (classes.Count == 0)
            {
                return;
            }

            var pending = new Queue<(Guid Id, InventoryEdge[] Path)>();
            pending.Enqueue((rootId, Array.Empty<InventoryEdge>()));
            var visited = new HashSet<Guid> { rootId };
            var reads = 0;
            while (pending.Count > 0)
            {
                var (parent, path) = pending.Dequeue();
                if (reads == RelationshipReadLimit || ElapsedSeconds() >= RelationshipDeadlineSeconds)
                {
                    var reason = reads == RelationshipReadLimit ? "Relationship read limit reached." : "Relationship time budget reached.";
                    RecordUnvisited(parent, pending, reason);
                    break;
                }

                reads++;
                IList<EnterpriseManagementRelationshipObject<PartialMonitoringObject>> edges;
                try
                {
                    edges = group.EntityObjects.GetRelationshipObjectsWhereSource<PartialMonitoringObject>(
                        parent, classes, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions());
                }
                catch (Exception ex)
                {
                    RecordDiscoveryIssue("descendants", parent, ex.Message);
                    continue;
                }

                var available = ExamineLimit - _examined;
                _examined += Math.Min(edges.Count, available);
                foreach (var edge in edges.Take(available)
                    .Where(edge => !edge.IsDeleted && edge.SourceObject.Id == parent)
                    .OrderBy(edge => edge.TargetObject.Id)
                    .ThenBy(edge => edge.RelationshipId))
                {
                    var child = edge.TargetObject;
                    if (visited.Contains(child.Id))
                    {
                        continue;
                    }

                    try
                    {
                        if (!_relationships.TryGetValue(edge.RelationshipId, out var relationship))
                        {
                            relationship = group.EntityTypes.GetRelationshipClass(edge.RelationshipId);
                            _relationships.Add(relationship.Id, relationship);
                        }

                        if (!classes.Any(allowed => relationship.Id == allowed.Id || relationship.IsSubtypeOf(allowed)))
                        {
                            continue;
                        }

                        var childPath = new InventoryEdge[path.Length + 1];
                        path.CopyTo(childPath, 0);
                        childPath[path.Length] = new InventoryEdge(parent, child.Id, relationship.Id, relationship.Name);
                        visited.Add(child.Id);
                        pending.Enqueue((child.Id, childPath));
                        Project(child, childPath);
                    }
                    catch (Exception ex)
                    {
                        RecordDiscoveryIssue("relationship", child.Id, ex.Message);
                    }
                }

                if (edges.Count > available)
                {
                    RecordUnvisited(parent, pending, "Inventory edge limit reached.");
                    break;
                }
            }
        }

        private List<ManagementPackRelationship> ReadRelationshipClasses(Guid rootId)
        {
            var classes = new List<ManagementPackRelationship>();
            try
            {
                classes.Add(group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting));
            }
            catch (Exception ex)
            {
                RecordDiscoveryIssue("hosting", rootId, ex.Message);
            }

            try
            {
                classes.AddRange(group.EntityTypes.GetRelationshipClasses(
                    new ManagementPackRelationshipCriteria($"Name = '{SqlContainment}'")));
            }
            catch (Exception ex)
            {
                RecordDiscoveryIssue("workload containment", rootId, ex.Message);
            }

            return classes;
        }

        private void RecordUnvisited(Guid parent, Queue<(Guid Id, InventoryEdge[] Path)> pending, string reason)
        {
            RecordDiscoveryIssue("descendants", parent, reason, "cut");
            foreach (var branch in pending)
            {
                _issues.Add(new InventoryIssue("descendants", branch.Id, reason));
            }
        }

        private void RecordDiscoveryIssue(string scope, Guid id, string reason, string status = "unreadable")
        {
            _issues.Add(new InventoryIssue(scope, id, reason));
            if (criteria.WithinObjectId.HasValue && (_scopedStatus is null || status == "unreadable"))
            {
                _scopedStatus = status;
            }
        }

        private double ElapsedSeconds() => (Stopwatch.GetTimestamp() - _startedTimestamp) / (double)Stopwatch.Frequency;

        private void Project(PartialMonitoringObject item, InventoryEdge[]? path)
        {
            if (_rows.ContainsKey(item.Id))
            {
                return;
            }

            try
            {
                var actualClasses = item.GetMostDerivedClasses().OrderBy(itemClass => itemClass.Name, StringComparer.Ordinal);
                var choices = actualClasses.Select(itemClass => (Class: itemClass, Kind: Classify(itemClass))).ToArray();
                var chosen = choices.FirstOrDefault(choice => criteria.Type == "any" ? choice.Kind.Role is not null : choice.Kind.Type == criteria.Type);
                if (chosen.Class is null)
                {
                    if (choices.Length == 0)
                    {
                        RecordDiscoveryIssue("object class", item.Id, "No concrete class was readable.");
                        return;
                    }

                    if (criteria.Type != "any")
                    {
                        return;
                    }

                    chosen = choices[0];
                }

                var itemClass = chosen.Class;
                var (type, role, platform) = chosen.Kind;
                var qualifiedName = type == "server" ? item.Name : item.FullName;
                if (type == "server" && string.IsNullOrWhiteSpace(qualifiedName))
                {
                    RecordDiscoveryIssue("server identity", item.Id, "The discovered computer name was unavailable.");
                    return;
                }

                if (type == "server" ? !criteria.MatchesServerName(qualifiedName!) : !criteria.MatchesName(item.DisplayName))
                {
                    return;
                }

                var classLabel = itemClass.DisplayName ?? itemClass.Name;
                _rows.Add(item.Id, new InventoryRow(item.Id, item.DisplayName ?? qualifiedName ?? item.Id.ToString("D"),
                    new InventoryClass(itemClass.Id, itemClass.Name, classLabel), role ?? classLabel,
                    ReadHealth(item), platform, qualifiedName, path is null ? null : Array.AsReadOnly(path)));
            }
            catch (Exception ex)
            {
                RecordDiscoveryIssue("object identity or class", item.Id, ex.Message);
            }
        }

        private (string Type, string? Role, string? Platform) Classify(ManagementPackClass itemClass)
        {
            if (!_ancestry.TryGetValue(itemClass.Id, out var names))
            {
                names = new HashSet<string>(itemClass.GetBaseTypes().Select(type => type.Name), StringComparer.Ordinal)
                {
                    itemClass.Name,
                };
                _ancestry.Add(itemClass.Id, names);
            }

            return Classify(names);
        }

        private static (string Type, string? Role, string? Platform) Classify(HashSet<string> names)
        {
            if (names.Contains(Windows)) return ("server", "Servers", "windows");
            if (names.Contains(Unix)) return ("server", "Servers", names.Contains(Linux) ? "linux" : "unix");
            if (names.Contains(WindowsDisk) || names.Contains(UnixDisk)) return ("disk", "Disks", null);
            if (names.Contains(IisSite)) return ("iisSite", "IIS sites", null);
            if (names.Contains(SqlDatabase)) return ("database", "Databases", null);
            if (names.Contains("Microsoft.Windows.Server.OperatingSystem") || names.Contains("Microsoft.Unix.OperatingSystem"))
                return ("any", "Operating system", null);
            if (names.Contains("Microsoft.Windows.Server.NetworkAdapter") || names.Contains("Microsoft.Windows.ComputerNetworkAdapter") ||
                names.Contains("Microsoft.Unix.NetworkAdapter"))
                return ("any", "Network adapters", null);
            return ("any", null, null);
        }

        private static string ReadHealth(PartialMonitoringObject item)
        {
            try
            {
                return Words(item.HealthState);
            }
            catch (Exception)
            {
                return "unknown";
            }
        }
    }
}
