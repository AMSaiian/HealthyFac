using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.Infrastructure.Email.Smtp;
using HealthyFac.Shared.UnitTests.Email.Data;
using HealthyFac.Testing.Features;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace HealthyFac.Shared.UnitTests.Email;

[Feature(TestFeatures.Companies)]
public sealed class EmailExtensionsTests
{
    [Fact]
    public void AddEmail_WithSmtpProvider_ResolvesSmtpSenderWithoutResendOptions()
    {
        using var provider = BuildProvider(
            EmailExtensionsTestData.Settings(
                nameof(EmailProvider.Smtp),
                (EmailExtensionsTestData.SmtpHostKey, EmailExtensionsTestData.SmtpHost)));

        var validate = () => provider.GetRequiredService<IStartupValidator>().Validate();
        using var scope = provider.CreateScope();

        validate.Should().NotThrow();
        scope.ServiceProvider.GetRequiredService<IEmailSender>().Should().BeOfType<SmtpEmailSender>();
    }

    [Fact]
    public void AddEmail_WithResendProvider_ResolvesResendSenderWithoutSmtpOptions()
    {
        using var provider = BuildProvider(
            EmailExtensionsTestData.Settings(
                nameof(EmailProvider.Resend),
                (EmailExtensionsTestData.ApiTokenKey, EmailExtensionsTestData.ApiToken)));

        var validate = () => provider.GetRequiredService<IStartupValidator>().Validate();
        using var scope = provider.CreateScope();

        validate.Should().NotThrow();
        scope.ServiceProvider.GetRequiredService<IEmailSender>().Should().BeOfType<ResendEmailSender>();
    }

    [Fact]
    public void AddEmail_WithSmtpProvider_ValidatesSmtpOptions()
    {
        using var provider = BuildProvider(EmailExtensionsTestData.Settings(nameof(EmailProvider.Smtp)));

        var validate = () => provider.GetRequiredService<IStartupValidator>().Validate();

        validate.Should()
            .Throw<OptionsValidationException>()
            .WithMessage($"*{EmailValidationMessages.Smtp.HostRequired}*");
    }

    [Fact]
    public void AddEmail_WithResendProvider_ValidatesResendOptions()
    {
        using var provider = BuildProvider(EmailExtensionsTestData.Settings(nameof(EmailProvider.Resend)));

        var validate = () => provider.GetRequiredService<IStartupValidator>().Validate();

        validate.Should()
            .Throw<OptionsValidationException>()
            .WithMessage($"*{EmailValidationMessages.ApiTokenRequired}*");
    }

    [Fact]
    public void AddEmail_WithoutProvider_FailsStartupValidation()
    {
        using var provider = BuildProvider(EmailExtensionsTestData.Settings(provider: null));

        var validate = () => provider.GetRequiredService<IStartupValidator>().Validate();

        validate.Should()
            .Throw<OptionsValidationException>()
            .WithMessage($"*{EmailValidationMessages.Sender.ProviderRequired}*");
    }

    [Fact]
    public void AddEmail_WithUnknownProvider_Throws()
    {
        var act = () => BuildProvider(EmailExtensionsTestData.Settings(EmailExtensionsTestData.UnknownProvider));

        act.Should().Throw<InvalidOperationException>();
    }

    private static ServiceProvider BuildProvider(Dictionary<string, string?> settings)
    {
        var configuration = new ConfigurationBuilder().AddInMemoryCollection(settings).Build();
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddEmail(configuration);

        return services.BuildServiceProvider(validateScopes: true);
    }
}
