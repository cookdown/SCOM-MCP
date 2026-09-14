using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Knowledge;

/// <summary>Which markup the management pack author wrote the article in.</summary>
public enum KnowledgeFormat
{
    /// <summary>No article, or one that held no readable text.</summary>
    None = 0,

    /// <summary>Microsoft Assistance Markup Language, how knowledge has been authored since 2007.</summary>
    Maml = 1,

    /// <summary>HTML, which is what conversion from an Operations Manager 2005 pack produces.</summary>
    Html = 2,
}

/// <summary>
/// A management pack's product knowledge for a monitor or rule, rendered as Markdown.
/// </summary>
/// <remarks>
/// This is the text the console shows on an alert's Product Knowledge tab: what the alert
/// means, what usually causes it and what to do about it. It is written for a human reading a
/// console, and it is the single most useful thing to have alongside an alert.
/// </remarks>
public sealed class KnowledgeArticle
{
    [Description("The article rendered as Markdown, with the author's section headings preserved.")]
    public string Markdown { get; set; } = string.Empty;

    [Description("Which markup the article was written in before it was rendered.")]
    public KnowledgeFormat Format { get; set; }

    [Description("Three-letter language code of the article that was found, e.g. 'ENU'.")]
    public string? LanguageCode { get; set; }

    [Description("True when the article was longer than the cap and was cut short.")]
    public bool Truncated { get; set; }
}
