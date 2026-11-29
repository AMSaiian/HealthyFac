using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Smtp;
using HealthyFac.Shared.IntegrationTests.Email.Data;
using HealthyFac.Testing.Containers;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace HealthyFac.Shared.IntegrationTests.Email.Smtp.Data;

public sealed class MailpitFixture : IAsyncLifetime
{
    private readonly MailpitTestServer _server = new();

    private ServiceProvider _services = null!;

    public MailpitTestServer Server => _server;

    public IEmailSender EmailSender => _services.GetRequiredService<IEmailSender>();

    public async ValueTask InitializeAsync()
    {
        await _server.StartAsync();

        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(
                new Dictionary<string, string?>
                {
                    [$"{SmtpOptions.SectionName}:{nameof(SmtpOptions.Host)}"] = _server.SmtpHost,
                    [$"{SmtpOptions.SectionName}:{nameof(SmtpOptions.Port)}"] = _server.SmtpPort.ToString(),
                    [$"{SmtpOptions.SectionName}:{nameof(SmtpOptions.Security)}"] = nameof(SmtpSecurity.SslOnConnect),
                    [$"{SmtpOptions.SectionName}:{nameof(SmtpOptions.IsRevocationCheckEnabled)}"] = bool.FalseString,
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.Provider)}"] = nameof(EmailProvider.Smtp),
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromAddress)}"] = EmailTestData.FromAddress,
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromName)}"] = EmailTestData.FromName,
                })
            .Build();

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddEmail(configuration);
        _services = services.BuildServiceProvider(validateScopes: true);
    }

    public async ValueTask DisposeAsync()
    {
        await _services.DisposeAsync();
        await _server.DisposeAsync();
    }
}
