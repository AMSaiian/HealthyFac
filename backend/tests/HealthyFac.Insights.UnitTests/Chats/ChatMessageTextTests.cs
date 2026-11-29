using HealthyFac.Insights.Domain.Chats.Messages;
using HealthyFac.Testing.Features;

namespace HealthyFac.Insights.UnitTests.Chats;

[Feature(TestFeatures.Chat)]
public sealed class ChatMessageTextTests
{
    private static readonly ChatMessageLink Machine =
        new(ChatLinkKind.Machine, Guid.CreateVersion7(), label: "MTC-420", position: 0);

    private static readonly ChatMessageLink Employee =
        new(ChatLinkKind.Employee, Guid.CreateVersion7(), label: "Petro Melnyk", position: 1);

    [Fact]
    public void Render_WithTwoPlaceholdersAndTwoLinks_PutsEachLabelAtItsOrder()
    {
        var text = $"Fix {ChatMessageText.Placeholder} for {ChatMessageText.Placeholder}";

        var rendered = ChatMessageText.Render(text, [Machine, Employee]);

        rendered.Should().Be("Fix @MTC-420 for @Petro Melnyk");
    }

    [Fact]
    public void Render_WithTheLinksInReverseOrder_GivesTheSameResult()
    {
        var text = $"Fix {ChatMessageText.Placeholder} for {ChatMessageText.Placeholder}";

        var rendered = ChatMessageText.Render(text, [Employee, Machine]);

        rendered.Should().Be("Fix @MTC-420 for @Petro Melnyk");
    }

    [Fact]
    public void Render_WithTwoLinksAtOnePosition_DoesNotThrowAndUsesTheFirstLabel()
    {
        var duplicate = new ChatMessageLink(ChatLinkKind.File, Guid.CreateVersion7(), label: "Manual", position: 0);
        var text = $"See {ChatMessageText.Placeholder}";

        var rendered = ChatMessageText.Render(text, [Machine, duplicate]);

        rendered.Should().Be("See @MTC-420");
    }

    [Fact]
    public void Render_WithoutPlaceholdersAndLinks_KeepsTheText()
    {
        ChatMessageText.Render(text: "Plain text", []).Should().Be("Plain text");
    }

    [Fact]
    public void Render_WithAPlaceholderWithoutALink_KeepsThePlaceholder()
    {
        var text = $"Fix {ChatMessageText.Placeholder}";

        ChatMessageText.Render(text, []).Should().Be(text);
    }
}
