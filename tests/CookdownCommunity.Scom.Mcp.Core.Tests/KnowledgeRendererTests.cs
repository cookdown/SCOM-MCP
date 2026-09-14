using System;
using CookdownCommunity.Scom.Mcp.Core.Knowledge;
using Xunit;

namespace CookdownCommunity.Scom.Mcp.Core.Tests;

public class KnowledgeRendererTests
{
    /// <summary>
    /// The shape SCOM actually stores: several sibling sections with no single root element,
    /// and the maml prefix declared on the first one only.
    /// </summary>
    private const string RealisticMaml =
        "<maml:section xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
        "<maml:title>Summary</maml:title>" +
        "<maml:para>The logical disk is running out of free space.</maml:para>" +
        "</maml:section>" +
        "<maml:section>" +
        "<maml:title>Resolutions</maml:title>" +
        "<maml:list class=\"ordered\">" +
        "<maml:listItem><maml:para>Delete unneeded files.</maml:para></maml:listItem>" +
        "<maml:listItem><maml:para>Extend the volume.</maml:para></maml:listItem>" +
        "</maml:list>" +
        "</maml:section>";

    [Fact]
    public void Given_FragmentWithUndeclaredPrefix_When_RenderMaml_Then_BothSectionsAreRendered()
    {
        var actual = KnowledgeRenderer.RenderMaml(RealisticMaml);

        Assert.Contains("## Summary", actual, StringComparison.Ordinal);
        Assert.Contains("The logical disk is running out of free space.", actual, StringComparison.Ordinal);
        Assert.Contains("## Resolutions", actual, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_OrderedList_When_RenderMaml_Then_ItemsAreNumbered()
    {
        var actual = KnowledgeRenderer.RenderMaml(RealisticMaml);

        Assert.Contains("1. Delete unneeded files.", actual, StringComparison.Ordinal);
        Assert.Contains("2. Extend the volume.", actual, StringComparison.Ordinal);
    }

    /// <summary>"unordered" contains "ordered", so a substring test would number bullet lists.</summary>
    [Fact]
    public void Given_UnorderedList_When_RenderMaml_Then_ItemsAreBulleted()
    {
        const string maml =
            "<maml:section xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
            "<maml:list class=\"unordered\">" +
            "<maml:listItem><maml:para>Check the event log.</maml:para></maml:listItem>" +
            "</maml:list></maml:section>";

        Assert.Equal("- Check the event log.", KnowledgeRenderer.RenderMaml(maml));
    }

    [Fact]
    public void Given_NestedSections_When_RenderMaml_Then_HeadingsStepDown()
    {
        const string maml =
            "<maml:section xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
            "<maml:title>Causes</maml:title>" +
            "<maml:section><maml:title>Disk growth</maml:title>" +
            "<maml:para>A log file grew.</maml:para></maml:section>" +
            "</maml:section>";

        var actual = KnowledgeRenderer.RenderMaml(maml);

        Assert.Contains("## Causes", actual, StringComparison.Ordinal);
        Assert.Contains("### Disk growth", actual, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_WhitespaceAcrossLines_When_RenderMaml_Then_ParagraphIsCollapsed()
    {
        const string maml =
            "<maml:section xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
            "<maml:para>\n    The disk\n    is full.\n  </maml:para></maml:section>";

        Assert.Equal("The disk is full.", KnowledgeRenderer.RenderMaml(maml));
    }

    [Fact]
    public void Given_MalformedXml_When_RenderMaml_Then_FallsBackToStrippingTags()
    {
        var actual = KnowledgeRenderer.RenderMaml("<maml:para>Unclosed text");

        Assert.Equal("Unclosed text", actual);
    }

    /// <summary>
    /// Knowledge is authored in management packs, which are not all ours. A DTD must not be
    /// processed, so the entity has to survive as literal text rather than be expanded.
    /// </summary>
    [Fact]
    public void Given_ContentDeclaringADtd_When_RenderMaml_Then_EntityIsNotExpanded()
    {
        const string hostile =
            "<!DOCTYPE doc [<!ENTITY secret \"expanded-entity-value\">]>" +
            "<maml:para xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">&secret;</maml:para>";

        var actual = KnowledgeRenderer.RenderMaml(hostile);

        Assert.DoesNotContain("expanded-entity-value", actual, StringComparison.Ordinal);
    }

    [Fact]
    public void Given_XmlDeclaration_When_RenderMaml_Then_ContentStillParses()
    {
        const string maml =
            "<?xml version=\"1.0\" encoding=\"utf-16\"?>" +
            "<maml:section xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
            "<maml:title>Summary</maml:title></maml:section>";

        Assert.Equal("## Summary", KnowledgeRenderer.RenderMaml(maml));
    }

    [Fact]
    public void Given_Html_When_RenderHtml_Then_TagsGoAndEntitiesAreDecoded()
    {
        var actual = KnowledgeRenderer.RenderHtml("<p>Disk &gt; 90% full</p><p>Free some space</p>");

        Assert.Equal("Disk > 90% full\n\nFree some space", actual);
    }

    [Fact]
    public void Given_OnlyHtmlContent_When_Render_Then_FormatIsHtml()
    {
        var actual = KnowledgeRenderer.Render(mamlContent: null, htmlContent: "<p>Old pack</p>");

        Assert.NotNull(actual);
        Assert.Equal(KnowledgeFormat.Html, actual!.Format);
        Assert.Equal("Old pack", actual.Markdown);
    }

    [Fact]
    public void Given_MamlThatRendersToNothing_When_Render_Then_HtmlIsUsedInstead()
    {
        var actual = KnowledgeRenderer.Render("   ", "<p>Fallback</p>");

        Assert.NotNull(actual);
        Assert.Equal(KnowledgeFormat.Html, actual!.Format);
    }

    [Theory]
    [InlineData(null, null)]
    [InlineData("", "")]
    [InlineData("   ", null)]
    public void Given_NoContent_When_Render_Then_ReturnsNull(string? maml, string? html) =>
        Assert.Null(KnowledgeRenderer.Render(maml, html));

    [Fact]
    public void Given_ArticleLongerThanTheCap_When_Render_Then_ItIsMarkedTruncated()
    {
        var maml =
            "<maml:para xmlns:maml=\"http://schemas.microsoft.com/maml/2004/10\">" +
            new string('x', 500) + "</maml:para>";

        var actual = KnowledgeRenderer.Render(maml, htmlContent: null, languageCode: "ENU", maxLength: 100);

        Assert.NotNull(actual);
        Assert.True(actual!.Truncated);
        Assert.Contains("_(truncated)_", actual.Markdown, StringComparison.Ordinal);
        Assert.Equal("ENU", actual.LanguageCode);
    }

    [Fact]
    public void Given_ArticleWithinTheCap_When_Render_Then_ItIsNotMarkedTruncated()
    {
        var actual = KnowledgeRenderer.Render(RealisticMaml, htmlContent: null);

        Assert.NotNull(actual);
        Assert.False(actual!.Truncated);
        Assert.Equal(KnowledgeFormat.Maml, actual.Format);
    }
}
