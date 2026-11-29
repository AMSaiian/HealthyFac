using HealthyFac.Insights.Application.Chats;
using HealthyFac.Insights.Domain.Chats.Messages;

namespace HealthyFac.Insights.IntegrationTests.Chats.Data;

public static class ChatSendTestData
{
    public const int TooManyLinks = 11;

    public static TheoryData<string, string, IReadOnlyList<ChatLinkInput>, string> InvalidInputs => new()
    {
        { "Empty", string.Empty, [], "text" },
        { "TooLong", new string(c: 'a', ChatLimits.TextMaxLength + 1), [], "text" },
        { "NullCharacter", "a\0b", [], "text" },
        {
            "ElevenLinks",
            ChatTestData.QuestionWithLinks(TooManyLinks),
            [.. Enumerable.Range(start: 0, TooManyLinks).Select(index => Link(Guid.CreateVersion7(), index))],
            "links"
        },
        {
            "DuplicateLink",
            ChatTestData.QuestionWithLinks(linkCount: 2),
            [Link(ChatTestData.MachineId), Link(ChatTestData.MachineId, position: 1)],
            "links"
        },
        {
            "OnePlaceholderTwoLinks",
            ChatTestData.QuestionWithLinks(linkCount: 1),
            [Link(Guid.CreateVersion7()), Link(Guid.CreateVersion7(), position: 1)],
            "links"
        },
        {
            "TwoPlaceholdersSamePositions",
            ChatTestData.QuestionWithLinks(linkCount: 2),
            [Link(Guid.CreateVersion7()), Link(Guid.CreateVersion7())],
            "links"
        },
        {
            "NoPlaceholderOneLink",
            ChatTestData.Question,
            [Link(Guid.CreateVersion7())],
            "links"
        },
    };

    public static ChatLinkInput Link(Guid entityId, int position = 0) =>
        new() { Kind = ChatLinkKind.Machine, EntityId = entityId, Position = position };
}
