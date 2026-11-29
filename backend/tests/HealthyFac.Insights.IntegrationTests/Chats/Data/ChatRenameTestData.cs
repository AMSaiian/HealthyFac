using HealthyFac.Insights.Domain.Chats;

namespace HealthyFac.Insights.IntegrationTests.Chats.Data;

public static class ChatRenameTestData
{
    public static TheoryData<string, string> InvalidTitles => new()
    {
        { "Empty", string.Empty },
        { "Blank", "   " },
        { "TooLong", new string(c: 'a', Chat.TitleMaxLength + 1) },
        { "LineBreak", "first\nsecond" },
    };
}
