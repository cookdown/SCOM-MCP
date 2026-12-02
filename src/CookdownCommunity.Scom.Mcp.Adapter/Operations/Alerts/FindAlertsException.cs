using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>A known failure in collection or continuation, with a stable code for the tool.</summary>
public sealed class FindAlertsException : InvalidOperationException
{
    internal FindAlertsException(string code, string message) : base(message)
    {
        Code = code;
    }

    public string Code { get; }
}
