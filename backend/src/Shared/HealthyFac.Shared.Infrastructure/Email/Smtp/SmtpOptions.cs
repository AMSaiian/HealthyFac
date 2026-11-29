using System.Net;
using FluentValidation;

namespace HealthyFac.Shared.Infrastructure.Email.Smtp;

public sealed record SmtpOptions
{
    public const string SectionName = "Smtp";

    public required string Host { get; init; }

    public int Port { get; init; } = EmailConstants.DefaultPort;

    public int TimeoutSeconds { get; init; } = EmailConstants.Timeout.DefaultSeconds;

    public SmtpSecurity Security { get; init; } = SmtpSecurity.StartTls;

    /// <summary>
    /// MailKit checks the revocation of the server certificate while this is <see langword="true"/>. The Mailpit
    /// setups set <see langword="false"/>, because an mkcert certificate has no CRL or OCSP address. Every other
    /// deployment keeps the default.
    /// </summary>
    public bool IsRevocationCheckEnabled { get; init; } = true;

    public string? UserName { get; init; }

    public string? Password { get; init; }
}

public sealed class SmtpOptionsValidator : AbstractValidator<SmtpOptions>
{
    public SmtpOptionsValidator()
    {
        RuleFor(options => options.Host)
            .NotEmpty()
            .WithMessage(EmailValidationMessages.Smtp.HostRequired);

        RuleFor(options => options.Port)
            .InclusiveBetween(IPEndPoint.MinPort, IPEndPoint.MaxPort)
            .WithMessage(EmailValidationMessages.Smtp.PortOutOfRange);

        RuleFor(options => options.TimeoutSeconds)
            .InclusiveBetween(EmailConstants.Timeout.MinSeconds, EmailConstants.Timeout.MaxSeconds)
            .WithMessage(EmailValidationMessages.TimeoutOutOfRange);

        RuleFor(options => options)
            .Must(options => string.IsNullOrWhiteSpace(options.UserName)
                == string.IsNullOrWhiteSpace(options.Password))
            .WithMessage(EmailValidationMessages.Smtp.CredentialsIncomplete);
    }
}
