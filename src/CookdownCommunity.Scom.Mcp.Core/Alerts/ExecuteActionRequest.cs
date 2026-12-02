using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

public static class ActionExecutionLimits
{
    public const int PreviewMinutes = 15;
    public const int RepeatMinutes = 5;
    public const int WaitSeconds = 20;
    public const int OldEventHours = 1;
    public const int OutputLength = 4000;
    public const int ResultCap = 100;

    public const string Task = "task";
    public const string Diagnostic = "diagnostic";
    public const string Recovery = "recovery";

    public static bool IsCurrent(DateTime issuedUtc, DateTime nowUtc) =>
        issuedUtc <= nowUtc && nowUtc - issuedUtc < TimeSpan.FromMinutes(PreviewMinutes);
}

public sealed class ExecuteActionRequest(string kind, Guid actionId, Guid objectId,
    Guid? eventId, IReadOnlyDictionary<string, string>? parameters, Guid? runId, DateTime? confirmedAtUtc)
{
    public string Kind { get; } = kind;
    public Guid ActionId { get; } = actionId;
    public Guid ObjectId { get; } = objectId;
    public Guid? EventId { get; } = eventId;
    public IReadOnlyDictionary<string, string>? Parameters { get; } = parameters;
    public Guid? RunId { get; } = runId;
    public DateTime? ConfirmedAtUtc { get; } = confirmedAtUtc;
}

public sealed class ActionExecutionTiming
{
    public double? PreSubmitMs { get; set; }
    public double? EventMs { get; set; }
    public double? SubmitMs { get; set; }
    public double? PollMs { get; set; }
}

public sealed class ActionPreviewToken(string value, DateTime expires)
{
    public const string InvalidError =
        "This preview token is not for this run. Preview again before asking the user to confirm. Nothing was run.";

    public static string? ConfirmationError(DateTime? issuedUtc, DateTime nowUtc)
    {
        if (issuedUtc is not DateTime issued || issued > nowUtc)
        {
            return InvalidError;
        }

        return ActionExecutionLimits.IsCurrent(issued, nowUtc)
            ? null
            : FormattableString.Invariant(
                $"This preview token expired at {issued.AddMinutes(ActionExecutionLimits.PreviewMinutes):O}. Preview again before asking the user to confirm. Nothing was run.");
    }

    public string Value { get; } = value;
    public DateTime Expires { get; } = expires;
}
