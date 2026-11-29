using System.Text.RegularExpressions;
using HealthyFac.Insights.Application.Chats;
using HealthyFac.Shared.Application.RichText;
using Markdig;
using Markdig.Renderers;
using Markdig.Renderers.Html;
using Markdig.Syntax;
using Markdig.Syntax.Inlines;

namespace HealthyFac.Insights.Infrastructure.Chats;

/// <summary>
/// Renders the Markdown of an answer with Markdig. Raw HTML in the Markdown is escaped, and a soft line break becomes
/// a hard one, because the model writes one line break for one line. A link opens in a new tab, as a stored editor link
/// does, and an image becomes its alt text.
/// </summary>
/// <remarks>
/// Each top-level block renders on its own, so the renderer can put one empty paragraph between 2 blocks, as the
/// editors of the web app do. Each block is sanitized on its own, so a block that the allow-list removes (a thematic
/// break) adds no separator. The Markdig output holds line feeds between tags only, so they are removed before the
/// sanitizer runs.
/// </remarks>
public sealed class MarkdigChatAnswerRenderer(IRichTextPolicy richTextPolicy) : IChatAnswerRenderer
{
    private const string BlockSeparator = "<p><br></p>";
    private const string EmptyParagraph = "<p></p>";
    private const string TargetAttribute = "target";
    private const string BlankTarget = "_blank";
    private const string RelAttribute = "rel";
    private const string NoOpenerRel = "noopener noreferrer";

    private static readonly MarkdownPipeline Pipeline = new MarkdownPipelineBuilder()
        .DisableHtml()
        .UseSoftlineBreakAsHardlineBreak()
        .Build();

    private static readonly Regex LineFeedAroundTagsRegex = new(
        pattern: @"\n(?=<)|(?<=>)\n",
        RegexOptions.CultureInvariant | RegexOptions.Compiled,
        TimeSpan.FromSeconds(value: 1));

    private readonly IRichTextPolicy _richTextPolicy = richTextPolicy;

    public string ToHtml(string markdown)
    {
        if (string.IsNullOrWhiteSpace(markdown))
        {
            return string.Empty;
        }

        var document = Markdown.Parse(markdown, Pipeline);
        PrepareLinks(document);

        var blocks = document
            .Select(block =>
            {
                using var writer = new StringWriter();
                var renderer = new HtmlRenderer(writer);
                Pipeline.Setup(renderer);
                renderer.Render(block);

                return _richTextPolicy
                    .Sanitize(LineFeedAroundTagsRegex.Replace(writer.ToString(), string.Empty).Trim());
            })
            .Where(html => html.Length > 0 && html != EmptyParagraph);

        return string.Join(BlockSeparator, blocks);
    }

    private static void PrepareLinks(MarkdownDocument document)
    {
        foreach (var autolink in document.Descendants<AutolinkInline>())
        {
            AddNewTabAttributes(autolink.GetAttributes());
        }

        foreach (var link in document.Descendants<LinkInline>().ToList())
        {
            if (!link.IsImage)
            {
                AddNewTabAttributes(link.GetAttributes());

                continue;
            }

            var altText = string.Concat(
                link.Descendants<LiteralInline>().Select(literal => literal.Content.ToString()));

            link.ReplaceBy(new LiteralInline(altText), copyChildren: false);
        }
    }

    private static void AddNewTabAttributes(HtmlAttributes attributes)
    {
        attributes.AddProperty(TargetAttribute, BlankTarget);
        attributes.AddProperty(RelAttribute, NoOpenerRel);
    }
}
