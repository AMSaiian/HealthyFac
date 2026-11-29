using System.Linq.Expressions;
using HealthyFac.Insights.Domain.Chats;
using HealthyFac.Insights.Domain.Chats.Messages;

namespace HealthyFac.Insights.Application.Chats;

/// <summary>
/// Maps a stored chat and its messages to the responses of the send use cases.
/// </summary>
public static class ChatMessageMapping
{
    /// <summary>
    /// The one mapping of a stored message to its response. A query uses the expression, so the database builds the
    /// response, and <see cref="ToResponse"/> compiles it for a loaded message. The links follow
    /// their position and the drafts follow their creation. The expression leaves
    /// <see cref="ChatMessageResponse.Html"/> out, because the database cannot render Markdown:
    /// <c>WithHtml</c> sets it.
    /// </summary>
    public static readonly Expression<Func<ChatMessage, ChatMessageResponse>> ToResponseExpression =
        message => new ChatMessageResponse
        {
            Id = message.Id,
            Sequence = message.Sequence,
            Role = message.Role,
            Kind = message.Kind,
            State = message.State,
            Text = message.Text,
            CreatedAt = message.CreatedAt,
            ErrorCode = message.ErrorCode,
            Links = message.Links
                .OrderBy(link => link.Position)
                .Select(link => new ChatLinkResponse
                {
                    Kind = link.Kind,
                    EntityId = link.EntityId,
                    Label = link.Label,
                    Position = link.Position,
                })
                .ToList(),
            Drafts = message.Drafts
                .OrderBy(draft => draft.CreatedAt)
                .Select(draft => new ChatDraftResponse
                {
                    Kind = draft.Kind,
                    DraftId = draft.DraftId,
                    Title = draft.Title,
                    TargetMachineId = draft.TargetMachineId,
                    IsCommitted = draft.IsCommitted,
                })
                .ToList(),
        };

    private static readonly Func<ChatMessage, ChatMessageResponse> CompiledResponse = ToResponseExpression.Compile();

    extension(ChatMessage message)
    {
        public ChatMessageResponse ToResponse() => CompiledResponse(message);
    }

    extension(ChatMessageResponse response)
    {
        /// <summary>
        /// Adds the rendered HTML to the response of an assistant message.
        /// </summary>
        /// <param name="renderer">Renders the Markdown text.</param>
        /// <returns>
        /// The response with <see cref="ChatMessageResponse.Html"/>, or the same response for a user message.
        /// </returns>
        public ChatMessageResponse WithHtml(IChatAnswerRenderer renderer) =>
            response.Role == ChatMessageRole.Assistant
                ? response with { Html = renderer.ToHtml(response.Text) }
                : response;
    }

    extension(Chat chat)
    {
        /// <summary>
        /// Maps the chat to its header. The chat holds its live messages, so the count is the message count.
        /// </summary>
        /// <returns>The header of the chat.</returns>
        public ChatResponse ToResponse() =>
            new()
            {
                Id = chat.Id,
                Title = chat.Title,
                State = chat.State,
                MessageCount = chat.Messages.Count,
            };

        public ChatTurnResponse ToTurnResponse(
            ChatMessage user,
            ChatMessage assistant,
            IChatAnswerRenderer renderer
        ) =>
            new()
            {
                Chat = chat.ToResponse(),
                User = user.ToResponse().WithHtml(renderer),
                Assistant = assistant.ToResponse().WithHtml(renderer),
            };
    }
}
