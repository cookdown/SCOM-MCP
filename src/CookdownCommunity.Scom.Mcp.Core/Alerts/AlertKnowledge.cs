namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The raising workflow's knowledge, rendered as Markdown.</summary>
public sealed class AlertKnowledge
{
    public AlertKnowledge(string markdown, string format, bool truncated, string? languageCode = null)
    {
        Markdown = markdown;
        Format = format;
        Truncated = truncated;
        LanguageCode = languageCode;
    }

    public string Markdown { get; }
    public string Format { get; }
    public bool Truncated { get; }
    public string? LanguageCode { get; }
}
