using HealthyFac.Insights.Domain.Chats;

namespace HealthyFac.Insights.Application.Chats;

/// <summary>
/// Defines the error messages and the stable keys of the chat use cases.
/// </summary>
public static class ChatErrors
{
    /// <summary>The stable key that the web app maps to a text: the reply to the message still runs.</summary>
    public const string TurnInProgress = "turnInProgress";

    /// <summary>The stable key that the web app maps to a text: the chat takes no new message.</summary>
    public const string ChatBlocked = "chatBlocked";

    public const string CompanyIdRequired = "The company is required.";
    public const string ChatIdRequired = "The chat is required.";
    public const string MessageIdRequired = "The message is required.";
    public const string ChatNotFound = "The chat does not exist.";
    public const string MessageNotFound = "The message does not exist.";
    public const string NotAUserMessage = "Only a message of the user can be deleted.";
    public const string ChatChanged = "The chat changed while the message was deleted. Try again.";
    public const string ChatDeleteChanged = "The chat changed while it was deleted. Try again.";
    public const string ChatRenameChanged = "The chat changed while it was renamed. Try again.";
    public const string TitleRequired = "The title is required.";
    public static readonly string TitleTooLong = $"The title holds at most {Chat.TitleMaxLength} characters.";
    public const string TurnConflict = "The chat changed while the message was sent. Try again.";
    public static readonly string LinksTooMany = $"A message holds at most {ChatLimits.LinksMaxCount} links.";
    public const string LinkNotReadable = "The linked entity does not exist, or you may not read it.";
    public const string LinksDuplicate = "A message holds each link only once.";

    public const string LinkPlaceholdersMismatch =
        "The text must hold one placeholder per link, and the link positions must be 0 to the link count minus 1, "
        + "each once.";

    public const string BeforeInvalid = "The position before which the messages start must be at least 1.";
}
