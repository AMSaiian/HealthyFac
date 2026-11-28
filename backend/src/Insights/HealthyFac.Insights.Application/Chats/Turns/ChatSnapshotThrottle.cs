using System.Text;
using HealthyFac.Shared.Application.Realtime;

namespace HealthyFac.Insights.Application.Chats.Turns;

/// <summary>
/// Collects the text of a running turn and pushes its rendered HTML to the chat owner at most once per interval. The
/// first piece goes out at once. <see cref="Flush"/> pushes the text that is still pending.
/// </summary>
public sealed class ChatSnapshotThrottle
{
    private readonly IChatAnswerRenderer _renderer;
    private readonly IRealtimeNotifier _notifier;
    private readonly TimeProvider _timeProvider;
    private readonly StringBuilder _text = new();
    private readonly TimeSpan _interval;
    private readonly Guid _ownerUserId;
    private readonly Guid _chatId;
    private readonly Guid _messageId;

    /// <summary>
    /// Creates the throttle of one reply that streams.
    /// </summary>
    /// <param name="renderer">Renders the Markdown text of the snapshot to HTML.</param>
    /// <param name="notifier">Pushes the snapshot.</param>
    /// <param name="timeProvider">The clock of the interval.</param>
    /// <param name="interval">The shortest time between 2 pushes.</param>
    /// <param name="ownerUserId">The user who gets the pushes.</param>
    /// <param name="chatId">The chat of the turn.</param>
    /// <param name="messageId">The reply that streams.</param>
    public ChatSnapshotThrottle(
        IChatAnswerRenderer renderer,
        IRealtimeNotifier notifier,
        TimeProvider timeProvider,
        TimeSpan interval,
        Guid ownerUserId,
        Guid chatId,
        Guid messageId
    )
    {
        _renderer = renderer;
        _notifier = notifier;
        _timeProvider = timeProvider;
        _interval = interval;
        _ownerUserId = ownerUserId;
        _chatId = chatId;
        _messageId = messageId;
    }

    private long? _lastPushTimestamp;
    private int _sequence;
    private bool _isPending;
    private string? _activity;

    /// <summary>The full Markdown text that the throttle collected.</summary>
    public string Text => _text.ToString();

    /// <summary>
    /// Adds a piece of text and pushes the snapshot when the interval has passed since the last push.
    /// </summary>
    /// <param name="piece">The new text.</param>
    public void Append(string piece)
    {
        if (piece.Length == 0)
        {
            return;
        }

        _text.Append(piece);
        _activity = null;
        _isPending = true;

        if (_lastPushTimestamp is null || _timeProvider.GetElapsedTime(_lastPushTimestamp.Value) >= _interval)
        {
            Push();
        }
    }

    /// <summary>
    /// Sets the activity of the snapshots and pushes a snapshot at once. A tool call takes long, so the push is rare.
    /// The next piece of text clears the activity.
    /// </summary>
    /// <param name="activity">The value text of the tool group.</param>
    public void SetActivity(string activity)
    {
        _activity = activity;
        Push();
    }

    /// <summary>
    /// Pushes the snapshot when text is pending.
    /// </summary>
    public void Flush()
    {
        if (_isPending)
        {
            Push();
        }
    }

    private void Push()
    {
        _sequence++;
        _lastPushTimestamp = _timeProvider.GetTimestamp();
        _isPending = false;

        _notifier.AddChatTurnUpdate(
            _ownerUserId,
            new ChatTurnUpdate
            {
                ChatId = _chatId,
                MessageId = _messageId,
                Sequence = _sequence,
                Html = _renderer.ToHtml(_text.ToString()),
                Activity = _activity,
            });

        _notifier.Push();
    }
}
