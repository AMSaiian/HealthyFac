namespace HealthyFac.Insights.Application.Chats;

/// <summary>
/// Turns the Markdown of an assistant answer into the HTML that the rich text view of the web app shows.
/// </summary>
public interface IChatAnswerRenderer
{
    /// <summary>
    /// Renders the Markdown and sanitizes the result with the editor allow-list, so the output holds no HTML that the
    /// editors cannot emit. Two top-level blocks are separated by one empty paragraph.
    /// </summary>
    /// <param name="markdown">The Markdown of the answer, also a partial answer of a running turn.</param>
    /// <returns>The sanitized HTML, or an empty string when the Markdown holds no text.</returns>
    string ToHtml(string markdown);
}
