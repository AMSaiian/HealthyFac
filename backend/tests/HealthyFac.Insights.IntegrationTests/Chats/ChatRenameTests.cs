using HealthyFac.Insights.Application.Chats;
using HealthyFac.Insights.IntegrationTests.Chats.Data;
using HealthyFac.Shared.Application.ErrorHandling;
using HealthyFac.Testing.Features;

namespace HealthyFac.Insights.IntegrationTests.Chats;

[Collection(ChatTurnCollection.Name)]
[Feature(TestFeatures.Chat)]
public sealed class ChatRenameTests(ChatTurnFixture fixture)
{
    private const string NewTitle = "Pump plan";

    private readonly ChatTurnFixture _fixture = fixture;

    [Fact]
    public async Task Rename_WithAValidTitle_StoresItAndKeepsTheLastActivity()
    {
        var chat = await _fixture.Inner.SaveChatAsync(ChatTestData.OwnerId, ChatTestData.CompanyId, turnCount: 1);
        _fixture.Time.Advance(TimeSpan.FromHours(hours: 1));

        var response = await _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, NewTitle);

        var stored = await _fixture.Inner.LoadChatAsync(chat.Id);
        response.Title.Should().Be(NewTitle);
        response.MessageCount.Should().Be(expected: 2);
        stored.Title.Should().Be(NewTitle);
        stored.LastActivityAt.Should().Be(chat.LastActivityAt);
    }

    [Theory]
    [MemberData(nameof(ChatRenameTestData.InvalidTitles), MemberType = typeof(ChatRenameTestData))]
    public async Task Rename_WithAnInvalidTitle_ThrowsAValidationFailureAndKeepsTheTitle(string caseName, string title)
    {
        var chat = await _fixture.Inner.SaveChatAsync(ChatTestData.OwnerId, ChatTestData.CompanyId, turnCount: 1);

        var act = () => _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, title);

        var thrown = await act.Should().ThrowAsync<AppValidationException>(caseName);
        var stored = await _fixture.Inner.LoadChatAsync(chat.Id);
        thrown.Which.Errors.Select(error => error.PropertyName).Distinct().Should().Equal("title");
        stored.Title.Should().Be(chat.Title);
    }

    [Fact]
    public async Task Rename_OfAChatOfAnotherUser_ThrowsNotFoundAndKeepsTheTitle()
    {
        var chat = await _fixture.Inner.SaveChatAsync(ChatTestData.OwnerId, ChatTestData.CompanyId, turnCount: 1);

        var act = () => _fixture.RenameAsync(ChatTestData.OtherUserId, chat.Id, NewTitle);

        await act.Should().ThrowAsync<NotFoundException>();
        var stored = await _fixture.Inner.LoadChatAsync(chat.Id);
        stored.Title.Should().Be(chat.Title);
    }

    [Fact]
    public async Task Rename_OfADeletedChat_ThrowsNotFound()
    {
        var chat = await _fixture.Inner.SaveChatAsync(ChatTestData.OwnerId, ChatTestData.CompanyId, turnCount: 1);
        await _fixture.Inner.SoftDeleteChatAsync(chat.Id);

        var act = () => _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, NewTitle);

        await act.Should().ThrowAsync<NotFoundException>();
    }

    [Fact]
    public async Task Rename_WhileAReplyStreamsForLessThanTheLimit_ThrowsAConflictWithTurnInProgress()
    {
        var chat = await _fixture.Inner.SaveChatAsync(
            ChatTestData.OwnerId,
            ChatTestData.CompanyId,
            turnCount: 1,
            arrange: running => running.AddTurn(ChatTestData.Question, [], _fixture.Time.GetUtcNow().UtcDateTime));

        _fixture.Time.Advance(TimeSpan.FromSeconds(seconds: 10));

        var act = () => _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, NewTitle);

        await act.Should().ThrowAsync<ConflictException>().WithMessage(ChatErrors.TurnInProgress);
        var stored = await _fixture.Inner.LoadChatAsync(chat.Id);
        stored.Title.Should().Be(chat.Title);
    }

    [Fact]
    public async Task Rename_AfterAReplyStreamedLongerThanTheLimit_Renames()
    {
        var chat = await _fixture.Inner.SaveChatAsync(
            ChatTestData.OwnerId,
            ChatTestData.CompanyId,
            turnCount: 1,
            arrange: running => running.AddTurn(ChatTestData.Question, [], _fixture.Time.GetUtcNow().UtcDateTime));

        _fixture.Time.Advance(TimeSpan.FromSeconds(seconds: 100));

        var response = await _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, NewTitle);

        response.Title.Should().Be(NewTitle);
    }

    [Fact]
    public async Task Rename_OfABlockedChat_Renames()
    {
        var chat = await _fixture.Inner.SaveChatAsync(
            ChatTestData.OwnerId, ChatTestData.CompanyId, turnCount: 1, arrange: blocked => blocked.Block());

        var response = await _fixture.RenameAsync(ChatTestData.OwnerId, chat.Id, NewTitle);

        response.Title.Should().Be(NewTitle);
    }
}
