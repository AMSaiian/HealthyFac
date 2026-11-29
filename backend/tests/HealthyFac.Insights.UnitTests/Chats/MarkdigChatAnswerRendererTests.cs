using HealthyFac.Insights.Infrastructure.Chats;
using HealthyFac.Insights.UnitTests.Chats.Data;
using HealthyFac.Shared.Infrastructure.RichText;
using HealthyFac.Testing.Features;

namespace HealthyFac.Insights.UnitTests.Chats;

[Feature(TestFeatures.Chat)]
public sealed class MarkdigChatAnswerRendererTests
{
    private readonly MarkdigChatAnswerRenderer _renderer = new(new HtmlSanitizerRichTextPolicy());

    [Theory]
    [MemberData(
        nameof(MarkdigChatAnswerRendererTestData.ExactCases), MemberType = typeof(MarkdigChatAnswerRendererTestData))]
    public void ToHtml_WithMarkdown_RendersTheAllowedFormats(string markdown, string expected)
    {
        var html = _renderer.ToHtml(markdown);

        html.Should().Be(expected);
    }

    [Fact]
    public void ToHtml_WithABlockAfterAParagraph_AddsOneSeparatorBetweenThemOnly()
    {
        var html = _renderer.ToHtml(markdown: "p1\n\n- x");

        html.Should().NotStartWith("<p><br></p>").And.NotEndWith("<p><br></p>");
        html.Split(separator: "<p><br></p>").Should().HaveCount(expected: 2);
    }

    [Theory]
    [MemberData(
        nameof(MarkdigChatAnswerRendererTestData.EscapedCases), MemberType = typeof(MarkdigChatAnswerRendererTestData))]
    public void ToHtml_WithRawHtml_ShowsItAsEscapedText(string markdown, string forbiddenMarkup)
    {
        var html = _renderer.ToHtml(markdown);

        html.Should().NotContain(forbiddenMarkup);
        html.Should().Contain("&lt;");
    }

    [Theory]
    [MemberData(
        nameof(MarkdigChatAnswerRendererTestData.TableMarkdown),
        MemberType = typeof(MarkdigChatAnswerRendererTestData))]
    public void ToHtml_WithATable_KeepsTheTextAndNoTable(string markdown)
    {
        var html = _renderer.ToHtml(markdown);

        html.Should().NotContain("<table").And.Contain("| a | b |").And.Contain("| 1 | 2 |");
    }
}
