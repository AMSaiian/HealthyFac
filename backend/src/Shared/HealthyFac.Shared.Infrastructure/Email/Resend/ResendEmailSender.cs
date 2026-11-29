using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Application.Observability;
using Microsoft.Extensions.Options;
using Resend;
using ResendMessage = Resend.EmailMessage;

namespace HealthyFac.Shared.Infrastructure.Email.Resend;

/// <summary>
/// Sends email through the Resend API with the Resend SDK.
/// </summary>
/// <remarks>
/// The API accept is the durable step and the last step of the send, so nothing follows it. The idempotency key of
/// the message makes an inbox retry within 24 hours send no second email. The sender has its own timeout
/// <see cref="ResendOptions.TimeoutSeconds"/>, because the send runs inside the inbox transaction and the SDK sets
/// none: a stalled API would hold the row lock. The sender does not retry the HTTP call, because the inbox retries.
/// The send writes one <c>Email.Send</c> span, which holds the <c>HttpClient</c> span. The span, the logs, and the
/// failures hold no recipient, body, key, or token.
/// </remarks>
/// <param name="resend">The Resend SDK client.</param>
/// <param name="emailOptions">The validated sender address of the deployment.</param>
/// <param name="resendOptions">The validated Resend settings.</param>
/// <param name="timeProvider">Drives the own timeout.</param>
public sealed class ResendEmailSender(
    IResend resend,
    IOptions<EmailOptions> emailOptions,
    IOptions<ResendOptions> resendOptions,
    TimeProvider timeProvider
) : IEmailSender
{
    private readonly IResend _resend = resend;
    private readonly IOptions<EmailOptions> _emailOptions = emailOptions;
    private readonly IOptions<ResendOptions> _resendOptions = resendOptions;
    private readonly TimeProvider _timeProvider = timeProvider;

    public async Task SendAsync(Application.Email.EmailMessage message, CancellationToken cancellationToken)
    {
        var timeoutSeconds = _resendOptions.Value.TimeoutSeconds;
        var resendMessage = CreateMessage(_emailOptions.Value, message);

        using var activity = EmailActivitySource.Instance.StartActivity(ObservabilityConstants.Spans.EmailSend);
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(timeoutSeconds), _timeProvider);
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, timeout.Token);

        try
        {
            if (message.IdempotencyKey is null)
            {
                await _resend.EmailSendAsync(resendMessage, linked.Token);
            }
            else
            {
                await _resend.EmailSendAsync(message.IdempotencyKey, resendMessage, linked.Token);
            }

            activity.MarkSuccess();
        }
        catch (OperationCanceledException exception)
            when (timeout.IsCancellationRequested && !cancellationToken.IsCancellationRequested)
        {
            var timedOut = ResendErrors.TimedOut(timeoutSeconds, exception);
            activity.MarkException(timedOut);

            throw timedOut;
        }
        catch (Exception exception) when (!cancellationToken.IsCancellationRequested)
        {
            activity.MarkException(exception);

            throw;
        }
    }

    private static ResendMessage CreateMessage(EmailOptions email, Application.Email.EmailMessage message) =>
        new()
        {
            From = new EmailAddress { Email = email.FromAddress, DisplayName = email.FromName },
            To = message.To,
            Subject = message.Subject,
            HtmlBody = message.HtmlBody,
            TextBody = message.TextBody,
        };
}
