using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Smtp;

namespace HealthyFac.Shared.UnitTests.Email.Smtp.Data;

public static class SmtpOptionsValidatorTestData
{
    private const string Host = "smtp.example.test";
    private const string UserName = "mailer";
    private const string Password = "secret";

    public static TheoryData<SmtpOptions> ValidOptions =>
    [
        CreateOptions(),
        CreateOptions(options => options with { UserName = UserName, Password = Password }),
        CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MinSeconds }),
        CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MaxSeconds }),
    ];

    public static TheoryData<SmtpOptions, string> InvalidOptionsWithExpectedError => new()
    {
        {
            CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MinSeconds - 1 }),
            EmailValidationMessages.TimeoutOutOfRange
        },
        {
            CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MaxSeconds + 1 }),
            EmailValidationMessages.TimeoutOutOfRange
        },
        {
            CreateOptions(options => options with { UserName = UserName }),
            EmailValidationMessages.Smtp.CredentialsIncomplete
        },
        {
            CreateOptions(options => options with { Password = Password }),
            EmailValidationMessages.Smtp.CredentialsIncomplete
        },
    };

    private static SmtpOptions CreateOptions(Func<SmtpOptions, SmtpOptions>? change = null)
    {
        var options = new SmtpOptions { Host = Host };

        return change is null ? options : change(options);
    }
}
