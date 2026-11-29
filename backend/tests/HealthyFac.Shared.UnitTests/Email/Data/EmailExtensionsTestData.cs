using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.Infrastructure.Email.Smtp;

namespace HealthyFac.Shared.UnitTests.Email.Data;

public static class EmailExtensionsTestData
{
    public const string FromAddress = "no-reply@example.test";
    public const string FromName = "HealthyFac";
    public const string SmtpHost = "smtp.example.test";
    public const string ApiToken = "re_test_token";
    public const string UnknownProvider = "Mailgun";

    public static readonly string SmtpHostKey = $"{SmtpOptions.SectionName}:{nameof(SmtpOptions.Host)}";
    public static readonly string ApiTokenKey = $"{ResendOptions.SectionName}:{nameof(ResendOptions.ApiToken)}";

    public static Dictionary<string, string?> Settings(string? provider, params (string Key, string Value)[] extra)
    {
        var settings = new Dictionary<string, string?>
        {
            [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromAddress)}"] = FromAddress,
            [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromName)}"] = FromName,
        };

        if (provider is not null)
        {
            settings[$"{EmailOptions.SectionName}:{nameof(EmailOptions.Provider)}"] = provider;
        }

        foreach (var (key, value) in extra)
        {
            settings[key] = value;
        }

        return settings;
    }
}
