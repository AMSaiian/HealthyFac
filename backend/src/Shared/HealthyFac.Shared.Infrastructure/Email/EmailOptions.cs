using FluentValidation;

namespace HealthyFac.Shared.Infrastructure.Email;

public sealed record EmailOptions
{
    public const string SectionName = "Email";

    /// <summary>
    /// The sender of the deployment. The type is nullable so that a missing value fails the start with
    /// <see cref="EmailValidationMessages.Sender.ProviderRequired"/> instead of picking
    /// <see cref="EmailProvider.Smtp"/>.
    /// </summary>
    public EmailProvider? Provider { get; init; }

    public required string FromAddress { get; init; }

    public required string FromName { get; init; }
}

public sealed class EmailOptionsValidator : AbstractValidator<EmailOptions>
{
    public EmailOptionsValidator()
    {
        RuleFor(options => options.Provider)
            .Cascade(CascadeMode.Stop)
            .NotNull()
            .WithMessage(EmailValidationMessages.Sender.ProviderRequired)
            .IsInEnum()
            .WithMessage(EmailValidationMessages.Sender.ProviderRequired);

        RuleFor(options => options.FromAddress)
            .Cascade(CascadeMode.Stop)
            .NotEmpty()
            .WithMessage(EmailValidationMessages.Sender.FromAddressInvalid)
            .EmailAddress()
            .WithMessage(EmailValidationMessages.Sender.FromAddressInvalid);
    }
}
