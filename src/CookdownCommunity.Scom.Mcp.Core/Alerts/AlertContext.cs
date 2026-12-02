namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The data that triggered an alert: SCOM's stored context, as raw text, cut to at most
/// <see cref="MaximumLength"/> characters.
/// </summary>
/// <remarks>Text from SCOM, returned as data.</remarks>
public sealed class AlertContext
{
    /// <summary>
    /// The one definition of the context cap, in UTF-16 characters (owner's value, product
    /// policy, not a verified technical limit).
    /// </summary>
    public const int MaximumLength = 8000;

    public AlertContext(string data, bool truncated)
    {
        Data = data;
        Truncated = truncated;
    }

    /// <summary>The context as SCOM stores it, at most <see cref="MaximumLength"/> characters; empty when none.</summary>
    public string Data { get; }

    /// <summary>True exactly when text was cut to fit <see cref="MaximumLength"/>.</summary>
    public bool Truncated { get; }
}
