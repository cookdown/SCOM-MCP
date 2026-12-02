namespace CookdownCommunity.Scom.Mcp.Core.Workflows;

/// <summary>One knowledge article on a workflow, as plain text.</summary>
/// <remarks>The text is from SCOM, returned as data and never acted on.</remarks>
public sealed class WorkflowKnowledgeArticle
{
    /// <summary>The <see cref="Type"/> of an article stored in a sealed pack.</summary>
    public const string ProductType = "product";

    /// <summary>The <see cref="Type"/> of an article stored in an unsealed pack.</summary>
    public const string CompanyType = "company";

    /// <summary>
    /// The most characters of <see cref="Text"/> returned per article: the owner's value, product
    /// policy, and the one definition of the cap. The number 8,000 also appears as literal text in
    /// <c>scom_get_workflow</c>'s description in <c>WorkflowTools.cs</c>, which must be kept equal
    /// (story 008 plan, complexity tracking).
    /// </summary>
    public const int MaximumTextLength = 8000;

    public WorkflowKnowledgeArticle(string type, WorkflowPackRef managementPack, string language, string text, bool truncated)
    {
        Type = type;
        ManagementPack = managementPack;
        Language = language;
        Text = text;
        Truncated = truncated;
    }

    /// <summary><c>product</c> when the article's pack is sealed, otherwise <c>company</c>.</summary>
    public string Type { get; }

    /// <summary>The pack the article is stored in.</summary>
    public WorkflowPackRef ManagementPack { get; }

    /// <summary>SCOM's language code, for example <c>ENU</c>.</summary>
    public string Language { get; }

    /// <summary>The article as plain text, at most <see cref="MaximumTextLength"/> characters.</summary>
    public string Text { get; }

    /// <summary>Whether <see cref="Text"/> was cut to the cap.</summary>
    public bool Truncated { get; }
}
