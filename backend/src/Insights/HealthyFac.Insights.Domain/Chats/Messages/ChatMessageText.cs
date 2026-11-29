using System.Text;

namespace HealthyFac.Insights.Domain.Chats.Messages;

/// <summary>
/// The text of a user message that holds links. The stored text has one <see cref="Placeholder"/> where a link
/// stands, so the web app can draw the link inline. Everything that reads the text without a chip (the title, the
/// model input) renders the placeholders first.
/// </summary>
public static class ChatMessageText
{
    /// <summary>The character that stands for one link in the stored text (U+FFFC, object replacement).</summary>
    public const char Placeholder = '\uFFFC';

    /// <summary>
    /// Replaces the n-th placeholder with <c>@</c> and the label of the link that has the position n-1. A placeholder
    /// without a link stays, and a link without a placeholder adds nothing. Of 2 links with one position (an old
    /// message), the first one counts.
    /// </summary>
    /// <param name="text">The stored text.</param>
    /// <param name="links">The links of the message, in any order.</param>
    /// <returns>The text with the labels in place of the placeholders.</returns>
    public static string Render(string text, IReadOnlyCollection<ChatMessageLink> links)
    {
        var labels = links
            .GroupBy(link => link.Position)
            .ToDictionary(group => group.Key, group => group.First().Label);

        var result = new StringBuilder(text.Length);
        var index = 0;

        foreach (var character in text)
        {
            if (character != Placeholder)
            {
                result.Append(character);

                continue;
            }

            if (labels.TryGetValue(index, out var label))
            {
                result.Append('@').Append(label);
            }
            else
            {
                result.Append(character);
            }

            index++;
        }

        return result.ToString();
    }
}
