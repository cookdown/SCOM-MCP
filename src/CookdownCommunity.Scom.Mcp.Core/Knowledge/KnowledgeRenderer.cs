using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace CookdownCommunity.Scom.Mcp.Core.Knowledge;

/// <summary>
/// Renders management pack product knowledge as Markdown.
/// </summary>
/// <remarks>
/// Knowledge is authored as MAML, an XML vocabulary the operations console renders for a
/// human. Handing that XML to a model verbatim would spend most of the tokens on angle
/// brackets, so it is reduced here to the structure that carries meaning: the author's section
/// headings, paragraphs and lists, and nothing else.
/// <para>
/// Everything about the input is hostile to a strict parser. The stored content is a fragment
/// with several root elements rather than a document, prefixes are sometimes left undeclared,
/// and packs converted from Operations Manager 2005 hold HTML instead. So the XML path is
/// tried, and anything it cannot parse falls through to tag stripping, which degrades to plain
/// text rather than to an error.
/// </para>
/// </remarks>
public static class KnowledgeRenderer
{
    /// <summary>
    /// Long enough for the longest real article, short enough that a pathological one cannot
    /// crowd out the alert it was fetched to explain.
    /// </summary>
    public const int DefaultMaxLength = 16000;

    private const string MamlNamespace = "http://schemas.microsoft.com/maml/2004/10";
    private const string XhtmlNamespace = "http://www.w3.org/1999/xhtml";

    private static readonly Regex XmlDeclaration =
        new Regex(@"^\s*<\?xml[^>]*\?>", RegexOptions.CultureInvariant);

    private static readonly Regex LineBreakTags =
        new Regex(@"</?\s*(br|p|div|li|tr|h[1-6])\b[^>]*>", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    private static readonly Regex AnyTag =
        new Regex(@"<[^>]*>", RegexOptions.CultureInvariant);

    private static readonly Regex ExcessBlankLines =
        new Regex(@"(\r?\n){3,}", RegexOptions.CultureInvariant);

    private static readonly Regex Whitespace =
        new Regex(@"\s+", RegexOptions.CultureInvariant);

    /// <summary>
    /// Renders whichever of the two content forms the article actually carries.
    /// </summary>
    /// <param name="mamlContent">The article's MAML, if it has any.</param>
    /// <param name="htmlContent">The article's HTML, used only when there is no MAML.</param>
    /// <param name="languageCode">Language code of the article that was found.</param>
    /// <param name="maxLength">Cap on the rendered Markdown.</param>
    /// <returns>Null when neither form holds any readable text.</returns>
    public static KnowledgeArticle? Render(
        string? mamlContent,
        string? htmlContent,
        string? languageCode = null,
        int maxLength = DefaultMaxLength)
    {
        var format = KnowledgeFormat.None;
        var rendered = string.Empty;

        if (!string.IsNullOrWhiteSpace(mamlContent))
        {
            format = KnowledgeFormat.Maml;
            rendered = RenderMaml(mamlContent!);
        }

        if (rendered.Length == 0 && !string.IsNullOrWhiteSpace(htmlContent))
        {
            format = KnowledgeFormat.Html;
            rendered = RenderHtml(htmlContent!);
        }

        if (rendered.Length == 0)
        {
            return null;
        }

        var truncated = maxLength > 0 && rendered.Length > maxLength;

        if (truncated)
        {
            rendered = rendered.Substring(0, maxLength).TrimEnd() + "\n\n_(truncated)_";
        }

        return new KnowledgeArticle
        {
            Markdown = rendered,
            Format = format,
            LanguageCode = languageCode,
            Truncated = truncated,
        };
    }

    /// <summary>
    /// Renders MAML, falling back to tag stripping if it will not parse as XML.
    /// </summary>
    public static string RenderMaml(string maml)
    {
        if (maml is null)
        {
            throw new ArgumentNullException(nameof(maml));
        }

        var root = TryParseFragment(maml);

        if (root is null)
        {
            return RenderHtml(maml);
        }

        var builder = new StringBuilder();

        // Level 1, not 2: every heading sits inside a section, and a section steps its
        // children down one. AppendHeading clamps, so the outermost titles land at level 2 —
        // whatever presents this article supplies the heading above them.
        RenderChildren(root, builder, headingLevel: 1, listDepth: 0);

        return Normalise(builder.ToString());
    }

    /// <summary>
    /// Reduces HTML, or any markup that would not parse, to plain text.
    /// </summary>
    public static string RenderHtml(string html)
    {
        if (html is null)
        {
            throw new ArgumentNullException(nameof(html));
        }

        // Block-level tags become the line breaks they were displaying, before the rest go.
        var text = LineBreakTags.Replace(html, "\n");
        text = AnyTag.Replace(text, string.Empty);
        text = WebUtility.HtmlDecode(text);

        var lines = text
            .Replace("\r\n", "\n")
            .Split('\n')
            .Select(line => Whitespace.Replace(line, " ").Trim());

        return Normalise(string.Join("\n", lines));
    }

    /// <summary>
    /// The stored content is a fragment with any number of root elements, and its prefixes are
    /// not reliably declared, so it is wrapped in a root that declares the two that matter.
    /// Redeclaring a prefix the fragment already declares is legal, so this is safe either way.
    /// </summary>
    private static XElement? TryParseFragment(string content)
    {
        var body = XmlDeclaration.Replace(content, string.Empty);

        var wrapped =
            "<knowledge xmlns:maml=\"" + MamlNamespace + "\" xmlns:xhtml=\"" + XhtmlNamespace + "\">" +
            body +
            "</knowledge>";

        var settings = new XmlReaderSettings
        {
            // Untrusted input from a management pack: no external entities, no DTD.
            DtdProcessing = DtdProcessing.Prohibit,
            XmlResolver = null,
            CloseInput = true,
        };

        try
        {
            using (var reader = XmlReader.Create(new StringReader(wrapped), settings))
            {
                return XDocument.Load(reader).Root;
            }
        }
        catch (XmlException)
        {
            return null;
        }
    }

    private static void RenderChildren(XElement parent, StringBuilder builder, int headingLevel, int listDepth)
    {
        foreach (var child in parent.Elements())
        {
            RenderElement(child, builder, headingLevel, listDepth);
        }
    }

    private static void RenderElement(XElement element, StringBuilder builder, int headingLevel, int listDepth)
    {
        switch (element.Name.LocalName.ToUpperInvariant())
        {
            case "SECTION":
                // Nested sections are subsections, so their headings step down a level.
                RenderChildren(element, builder, headingLevel + 1, listDepth);
                break;

            case "TITLE":
                AppendHeading(builder, InlineText(element), headingLevel);
                break;

            case "PARA":
            case "PARAGRAPH":
                AppendParagraph(builder, InlineText(element), listDepth);
                break;

            case "LIST":
                RenderList(element, builder, headingLevel, listDepth);
                break;

            case "LISTITEM":
                AppendListItem(builder, InlineText(element), listDepth, ordered: false, number: 1);
                break;

            default:
                // Unknown wrappers carry no meaning of their own, so descend through them —
                // but an element holding only text is content, and must not be dropped.
                if (element.HasElements)
                {
                    RenderChildren(element, builder, headingLevel, listDepth);
                }
                else
                {
                    AppendParagraph(builder, InlineText(element), listDepth);
                }

                break;
        }
    }

    private static void RenderList(XElement list, StringBuilder builder, int headingLevel, int listDepth)
    {
        var ordered = list
            .Attributes()
            // Exact, not a substring test: MAML's other list class is "unordered", which
            // contains "ordered" and would otherwise number every bullet list.
            .Any(a => a.Name.LocalName.Equals("class", StringComparison.OrdinalIgnoreCase)
                   && a.Value.Trim().Equals("ordered", StringComparison.OrdinalIgnoreCase));

        var number = 1;

        foreach (var item in list.Elements())
        {
            if (!item.Name.LocalName.Equals("listItem", StringComparison.OrdinalIgnoreCase))
            {
                RenderElement(item, builder, headingLevel, listDepth);
                continue;
            }

            AppendListItem(builder, InlineText(item), listDepth, ordered, number);
            number++;

            // A nested list renders under its item, one level further in.
            foreach (var nested in item.Elements().Where(e =>
                         e.Name.LocalName.Equals("list", StringComparison.OrdinalIgnoreCase)))
            {
                RenderList(nested, builder, headingLevel, listDepth + 1);
            }
        }
    }

    /// <summary>
    /// All text beneath an element, whitespace collapsed. Text belonging to a list nested
    /// inside this element is left out: it is rendered as its own items rather than folded
    /// into the text of the item containing it.
    /// </summary>
    private static string InlineText(XElement element)
    {
        var text = string.Concat(element
            .DescendantNodes()
            .OfType<XText>()
            .Where(node => !IsInsideNestedList(node, element))
            .Select(node => node.Value));

        return Whitespace.Replace(text, " ").Trim();
    }

    /// <summary>
    /// Walks only the span between the text and the element being rendered. Looking at the
    /// whole ancestor chain would find the list that the element is itself an item of, and
    /// discard the very text being asked for.
    /// </summary>
    private static bool IsInsideNestedList(XText node, XElement element)
    {
        for (var ancestor = node.Parent; ancestor is not null && ancestor != element; ancestor = ancestor.Parent)
        {
            if (ancestor.Name.LocalName.Equals("list", StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        return false;
    }

    private static void AppendHeading(StringBuilder builder, string text, int level)
    {
        if (text.Length == 0)
        {
            return;
        }

        EnsureBlankLine(builder);
        builder.Append('#', Math.Min(Math.Max(level, 2), 6)).Append(' ').Append(text).Append("\n\n");
    }

    private static void AppendParagraph(StringBuilder builder, string text, int listDepth)
    {
        if (text.Length == 0)
        {
            return;
        }

        EnsureBlankLine(builder);
        builder.Append(Indent(listDepth)).Append(text).Append("\n\n");
    }

    private static void AppendListItem(
        StringBuilder builder, string text, int listDepth, bool ordered, int number)
    {
        if (text.Length == 0)
        {
            return;
        }

        var marker = ordered
            ? number.ToString(CultureInfo.InvariantCulture) + "."
            : "-";

        builder.Append(Indent(listDepth)).Append(marker).Append(' ').Append(text).Append('\n');
    }

    private static string Indent(int listDepth) => new string(' ', listDepth * 2);

    private static void EnsureBlankLine(StringBuilder builder)
    {
        if (builder.Length > 0 && builder[builder.Length - 1] != '\n')
        {
            builder.Append('\n');
        }
    }

    private static string Normalise(string text) =>
        ExcessBlankLines.Replace(text.Replace("\r\n", "\n"), "\n\n").Trim();
}
