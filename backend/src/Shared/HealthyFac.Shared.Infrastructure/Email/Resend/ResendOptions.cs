using FluentValidation;
using HealthyFac.Shared.Application.Logging;

namespace HealthyFac.Shared.Infrastructure.Email.Resend;

public sealed record ResendOptions
{
    public const string SectionName = "Resend";

    [SensitiveData]
    public required string ApiToken { get; init; }

    public int TimeoutSeconds { get; init; } = EmailConstants.Timeout.DefaultSeconds;
}

public sealed class ResendOptionsValidator : AbstractValidator<ResendOptions>
{
    public ResendOptionsValidator()
    {
        RuleFor(options => options.ApiToken)
            .NotEmpty()
            .WithMessage(EmailValidationMessages.ApiTokenRequired);

        RuleFor(options => options.TimeoutSeconds)
            .InclusiveBetween(EmailConstants.Timeout.MinSeconds, EmailConstants.Timeout.MaxSeconds)
            .WithMessage(EmailValidationMessages.TimeoutOutOfRange);
    }
}
