using HealthyFac.Shared.Application.Logging;

namespace HealthyFac.Shared.Application.Email;

public sealed record EmailMessage
{
    [SensitiveData]
    public required string To { get; init; }

    public required string Subject { get; init; }

    [SensitiveData]
    public required string TextBody { get; init; }

    [SensitiveData]
    public required string HtmlBody { get; init; }

    /// <summary>
    /// Lets the provider drop a repeat of the same message. Resend drops a repeat with the same key for 24 hours;
    /// SMTP ignores the key.
    /// </summary>
    public string? IdempotencyKey { get; init; }
}
