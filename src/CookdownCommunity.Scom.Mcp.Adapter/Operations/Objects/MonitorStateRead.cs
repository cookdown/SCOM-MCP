using System.Collections.Generic;
using System.Linq;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

/// <summary>
/// The one read of a monitor's stored state on one object (story 011 research R5), shared by story
/// 010's monitor-close question and story 011's alert actions. Story 009's health-changes source
/// reads many objects through its own reader, and stays as it is.
/// </summary>
internal static class MonitorStateRead
{
    /// <summary>
    /// The first state row SCOM returns for <paramref name="monitor"/> on
    /// <paramref name="object"/>, or null when it returns none. A row with a null <c>Id</c> is not
    /// a stored state: the monitor applies but SCOM holds no state for it. Failures propagate.
    /// </summary>
    internal static MonitoringState? Read(PartialMonitoringObject @object, ManagementPackMonitor monitor)
    {
        // Typed as IEnumerable so the current overload is chosen: an array binds to the
        // [Obsolete] ICollection overload (CS0618).
        IEnumerable<ManagementPackMonitor> monitors = new[] { monitor };
        return @object.GetMonitoringStates(monitors)?.FirstOrDefault();
    }
}
