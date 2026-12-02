using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal static class DiagnosticRecoveryGuard
{
    internal const string Linked = "This diagnostic has a linked recovery. Use a standalone diagnostic. Nothing was run.";
    internal const string Unverified =
        "The server could not rule out linked recoveries for this diagnostic. Full management-group recovery definition visibility is required. Nothing was run.";

    internal static string? Check(Guid diagnosticId, Func<IEnumerable<(Guid RecoveryId, Guid? DiagnosticId)>?> readLinks)
    {
        try
        {
            if (readLinks() is not { } links)
            {
                return Unverified;
            }

            var incomplete = false;
            var seen = new HashSet<Guid>();
            foreach (var link in links)
            {
                if (link.RecoveryId != Guid.Empty && link.DiagnosticId == diagnosticId)
                {
                    return Linked;
                }

                incomplete |= link.RecoveryId == Guid.Empty || !seen.Add(link.RecoveryId) || link.DiagnosticId == Guid.Empty;
            }

            return incomplete ? Unverified : null;
        }
        catch (Exception)
        {
            return Unverified;
        }
    }
}
