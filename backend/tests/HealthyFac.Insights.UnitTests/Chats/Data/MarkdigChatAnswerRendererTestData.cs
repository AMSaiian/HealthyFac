namespace HealthyFac.Insights.UnitTests.Chats.Data;

public static class MarkdigChatAnswerRendererTestData
{
    /// <summary>The Markdown and the exact HTML of one allowed format.</summary>
    public static TheoryData<string, string> ExactCases => new()
    {
        { "**a**", "<p><strong>a</strong></p>" },
        { "*b*", "<p><em>b</em></p>" },
        { "- x\n- y", "<ul><li>x</li><li>y</li></ul>" },
        { "1. x\n2. y", "<ol><li>x</li><li>y</li></ol>" },
        {
            "[x](https://example.test)",
            "<p><a href=\"https://example.test\" target=\"_blank\" rel=\"noopener noreferrer\">x</a></p>"
        },
        { "line1\nline2", "<p>line1<br>line2</p>" },
        { "p1\n\np2", "<p>p1</p><p><br></p><p>p2</p>" },
        { "p1\n\n- x", "<p>p1</p><p><br></p><ul><li>x</li></ul>" },
        { "p1\n\n---\n\np2", "<p>p1</p><p><br></p><p>p2</p>" },
        { "## H", "H" },
        { "`code`", "<p>code</p>" },
        { "[x](javascript:alert(1))", "<p><a target=\"_blank\" rel=\"noopener noreferrer\">x</a></p>" },
        {
            "<https://example.test>",
            "<p><a href=\"https://example.test\" target=\"_blank\" rel=\"noopener noreferrer\">"
            + "https://example.test</a></p>"
        },
        { "![chart](https://x.test/a.png)", "<p>chart</p>" },
        { "text ![chart](https://x.test/a.png) more", "<p>text chart more</p>" },
        { "![](https://x.test/a.png)", "" },
        { "", "" },
        { "   \n ", "" },
    };

    /// <summary>The Markdown of a hostile input and the markup that no output holds.</summary>
    public static TheoryData<string, string> EscapedCases => new()
    {
        { "<script>x</script>", "<script" },
        { "<img src=x onerror=y>", "<img" },
        { "<b>z</b>", "<b>" },
    };

    public static TheoryData<string> TableMarkdown => ["| a | b |\n|---|---|\n| 1 | 2 |"];
}
