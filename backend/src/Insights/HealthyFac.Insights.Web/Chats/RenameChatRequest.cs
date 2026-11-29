using ApplicationRenameChatRequest = HealthyFac.Insights.Application.Chats.RenameChatRequest;

namespace HealthyFac.Insights.Web.Chats;

/// <summary>The body of a rename: the new title. The chat and the company come from the route and the token.</summary>
public record RenameChatRequest
{
    public required string Title { get; init; }
}

public static class RenameChatRequestExtensions
{
    extension(RenameChatRequest request)
    {
        public ApplicationRenameChatRequest ToApplicationRequest(Guid companyId, Guid chatId) =>
            new()
            {
                CompanyId = companyId,
                ChatId = chatId,
                Title = request.Title,
            };
    }
}
