using HealthyFac.Insights.Application.Chats;

namespace HealthyFac.Insights.UnitTests.Chats.Data;

public sealed class FakeChatAnswerRenderer : IChatAnswerRenderer
{
    public string ToHtml(string markdown) => markdown.Length == 0 ? string.Empty : "html:" + markdown;
}
