using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;
using CookdownCommunity.Scom.Mcp.Core.Workflows;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Workflows;

/// <summary>
/// Turns a stored knowledge article into plain text, and caps it (story 008 research R7 to R9).
/// Content is data: DTDs are prohibited, nothing is resolved, no link is followed and no script runs.
/// </summary>
internal static class KnowledgeText
{
    private const string MamlNamespace = "http://schemas.microsoft.com/maml/2004/10";

    private static readonly TimeSpan RegexTimeout = TimeSpan.FromSeconds(1);

    private static readonly Regex Comment = new Regex(@"<!--.*?(?:-->|$)", RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex ScriptOrStyle = new Regex(@"<(script|style)\b[^>]*>.*?(?:</\1\s*>|$)", RegexOptions.IgnoreCase | RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex Whitespace = new Regex(@"\s+", RegexOptions.None, RegexTimeout);
    private static readonly Regex Anchor = new Regex(@"<a\b([^>]*)>((?:(?!<a\b).)*?)</a\s*>", RegexOptions.IgnoreCase | RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex Attribute = new Regex(@"([^\s=/>]+)\s*=\s*(?:""([^""]*)""|'([^']*)'|([^\s>]+))", RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex Row = new Regex(@"<tr\b[^>]*>(.*?)(?:</tr\s*>|(?=<tr\b)|(?=</table\s*>)|$)", RegexOptions.IgnoreCase | RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex Cell = new Regex(@"<t[dh]\b[^>]*>(.*?)(?=</t[dh]\s*>|<t[dh]\b|$)", RegexOptions.IgnoreCase | RegexOptions.Singleline, RegexTimeout);
    private static readonly Regex ListItemStart = new Regex(@"<li\b[^>]*>", RegexOptions.IgnoreCase, RegexTimeout);
    private static readonly Regex LineBreak = new Regex(@"</?(?:p|div|h[1-6]|ul|ol|dl|dt|dd|table|thead|tbody|tfoot|tr|blockquote|pre|hr|section|article|header|footer)\b[^>]*>|<br\b[^>]*>|</li\s*>", RegexOptions.IgnoreCase, RegexTimeout);
    private static readonly Regex AnyTag = new Regex(@"<[^>]*>", RegexOptions.Singleline, RegexTimeout);

    /// <summary>MAML elements that hold a block of text: nested inside one line, they are kept apart by a space.</summary>
    private static readonly HashSet<string> MamlBlocks = new HashSet<string>(StringComparer.Ordinal)
    {
        "para", "title", "list", "listItem", "table", "row", "entry", "section",
    };

    /// <summary>MAML to plain text (R7). An <see cref="XmlException"/> propagates.</summary>
    internal static string FromMaml(string maml)
    {
        var settings = new XmlReaderSettings
        {
            ConformanceLevel = ConformanceLevel.Fragment,
            DtdProcessing = DtdProcessing.Prohibit,
            XmlResolver = null,
            IgnoreComments = true,
            IgnoreProcessingInstructions = true,
            MaxCharactersInDocument = 100000,
        };
        var names = new NameTable();
        var namespaces = new XmlNamespaceManager(names);
        namespaces.AddNamespace("maml", MamlNamespace);
        var context = new XmlParserContext(names, namespaces, null, XmlSpace.None);

        var lines = new List<string>();
        var current = new StringBuilder();
        using (var reader = XmlReader.Create(new StringReader(maml), settings, context))
        {
            reader.MoveToContent();
            while (!reader.EOF)
            {
                if (reader.NodeType == XmlNodeType.Element)
                {
                    Walk(XNode.ReadFrom(reader), lines, current);
                }
                else
                {
                    if (reader.NodeType == XmlNodeType.Text || reader.NodeType == XmlNodeType.CDATA)
                    {
                        current.Append(reader.Value);
                    }

                    reader.Read();
                }
            }
        }

        Flush(lines, current);
        return Join(lines);
    }

    /// <summary>
    /// Stored HTML to plain text (R8). A <see cref="RegexMatchTimeoutException"/> propagates.
    /// </summary>
    internal static string FromHtml(string stored)
    {
        // 1. Undo SCOM's one level of storage escaping, ampersand last.
        var html = stored.Replace("&lt;", "<").Replace("&gt;", ">").Replace("&amp;", "&");

        // 2. Comments, then script and style with their content. An unclosed one runs to the end.
        html = Comment.Replace(html, " ");
        html = ScriptOrStyle.Replace(html, " ");

        // 3. Line breaks typed in the source are whitespace, not lines: only markup makes a line.
        html = Whitespace.Replace(html, " ");

        // 4. A web link keeps its address; any other link keeps its text only. A link's text never
        // holds another link's start, so an unclosed anchor cannot swallow the next link.
        html = Anchor.Replace(html, m =>
        {
            var text = m.Groups[2].Value;
            var href = HrefOf(m.Groups[1].Value);
            return href is not null && IsWebAddress(href) ? text + " (" + href + ")" : text;
        });

        // 5. A table row is one line, its cells joined with " | ". Block tags at either end, and br,
        // become line breaks, and a list item's line starts with "- ".
        html = Row.Replace(html, m =>
            "\n" + string.Join(" | ", Cell.Matches(m.Groups[1].Value).Cast<Match>().Select(c => c.Groups[1].Value)) + "\n");
        html = ListItemStart.Replace(html, "\n- ");
        html = LineBreak.Replace(html, "\n");

        // 6. Every remaining tag goes.
        html = AnyTag.Replace(html, string.Empty);

        // 7. The authored HTML's own entities, once, after tag removal so decoded text never becomes markup.
        html = WebUtility.HtmlDecode(html);

        // 8. Whitespace and lines as for MAML.
        return Join(html.Split('\n').Select(Collapse));
    }

    /// <summary>
    /// Keeps at most <see cref="WorkflowKnowledgeArticle.MaximumTextLength"/> characters, one fewer
    /// when the last kept one would be a high surrogate (R9, as story 005's <c>CapContext</c>).
    /// </summary>
    internal static string Cut(string text, out bool truncated)
    {
        if (text.Length <= WorkflowKnowledgeArticle.MaximumTextLength)
        {
            truncated = false;
            return text;
        }

        var length = WorkflowKnowledgeArticle.MaximumTextLength;
        if (char.IsHighSurrogate(text[length - 1]))
        {
            length--;
        }

        truncated = true;
        return text.Substring(0, length);
    }

    private static void Walk(XNode node, List<string> lines, StringBuilder current)
    {
        if (node is XText text)
        {
            current.Append(text.Value);
            return;
        }

        if (!(node is XElement element))
        {
            return;
        }

        switch (element.Name.LocalName)
        {
            case "title":
            case "para":
                Flush(lines, current);
                var line = Inline(element);
                var inList = element.Ancestors().Any(a => a.Name.LocalName == "listItem");
                lines.Add(inList ? "- " + line : line);
                return;

            case "row":
                Flush(lines, current);
                lines.Add(string.Join(" | ", element.Elements().Where(e => e.Name.LocalName == "entry").Select(e => Collapse(Inline(e)))));
                return;

            case "navigationLink":
                current.Append(Link(element));
                return;

            default:
                foreach (var child in element.Nodes())
                {
                    Walk(child, lines, current);
                }

                return;
        }
    }

    /// <summary>An element's text on one line, with links written as text and address.</summary>
    private static string Inline(XElement element)
    {
        var builder = new StringBuilder();
        foreach (var node in element.Nodes())
        {
            if (node is XText text)
            {
                builder.Append(text.Value);
            }
            else if (node is XElement child)
            {
                var block = MamlBlocks.Contains(child.Name.LocalName);
                if (block)
                {
                    builder.Append(' ');
                }

                builder.Append(child.Name.LocalName == "navigationLink" ? Link(child) : Inline(child));
                if (block)
                {
                    builder.Append(' ');
                }
            }
        }

        return builder.ToString();
    }

    /// <summary>
    /// The anchor's own <c>href</c> value, or null. Attributes are read in turn, so neither
    /// <c>data-href</c> nor text inside another attribute's value is taken for it.
    /// </summary>
    private static string? HrefOf(string attributes)
    {
        foreach (Match a in Attribute.Matches(attributes))
        {
            if (string.Equals(a.Groups[1].Value, "href", StringComparison.OrdinalIgnoreCase))
            {
                return a.Groups[2].Success ? a.Groups[2].Value : a.Groups[3].Success ? a.Groups[3].Value : a.Groups[4].Value;
            }
        }

        return null;
    }

    private static string Link(XElement link)
    {
        var text = string.Concat(link.Elements().Where(e => e.Name.LocalName == "linkText").Select(e => e.Value));
        var href = link.Elements().Where(e => e.Name.LocalName == "uri")
            .Select(e => (string?)e.Attribute("href"))
            .FirstOrDefault(h => h is not null);
        return href is not null && IsWebAddress(href) ? text + " (" + href + ")" : text;
    }

    private static bool IsWebAddress(string href) =>
        href.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || href.StartsWith("https://", StringComparison.OrdinalIgnoreCase);

    private static void Flush(List<string> lines, StringBuilder current)
    {
        if (current.Length > 0)
        {
            lines.Add(current.ToString());
            current.Clear();
        }
    }

    private static string Join(IEnumerable<string> lines) =>
        string.Join("\n", lines.Select(Collapse).Where(l => l.Length > 0));

    /// <summary>Each run of whitespace becomes one space, and the line is trimmed.</summary>
    private static string Collapse(string line)
    {
        var builder = new StringBuilder(line.Length);
        var space = false;
        foreach (var c in line)
        {
            if (char.IsWhiteSpace(c))
            {
                space = true;
                continue;
            }

            if (space && builder.Length > 0)
            {
                builder.Append(' ');
            }

            space = false;
            builder.Append(c);
        }

        return builder.ToString();
    }
}
