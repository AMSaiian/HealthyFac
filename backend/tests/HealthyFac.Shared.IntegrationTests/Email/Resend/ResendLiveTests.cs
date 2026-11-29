using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.IntegrationTests.Email.Resend.Data;
using HealthyFac.Testing.Features;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend;

/// <summary>
/// Sends one real email through the Resend API. The test is explicit, so no normal run starts it. Set
/// <c>RESEND_API_KEY</c>, <c>RESEND_LIVE_TO</c>, and <c>EMAIL_FROM_ADDRESS</c> in the shell, then run
/// <c>dotnet test --project backend/tests/HealthyFac.Shared.IntegrationTests
/// --filter "FullyQualifiedName~ResendLiveTests" --explicit only</c>.
/// </summary>
[Feature(TestFeatures.Companies)]
public sealed class ResendLiveTests
{
    [Fact(Explicit = true)]
    public async Task SendAsync_WithRealApi_IsAccepted()
    {
        var apiKey = ReadVariable(ResendTestData.Live.ApiKeyVariable);
        var recipient = ReadVariable(ResendTestData.Live.RecipientVariable);
        var fromAddress = ReadVariable(ResendTestData.Live.FromAddressVariable);

        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(
                new Dictionary<string, string?>
                {
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.Provider)}"] = nameof(EmailProvider.Resend),
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromAddress)}"] = fromAddress,
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromName)}"] = ResendTestData.Live.FromName,
                    [$"{ResendOptions.SectionName}:{nameof(ResendOptions.ApiToken)}"] = apiKey,
                })
            .Build();

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddEmail(configuration);
        await using var provider = services.BuildServiceProvider(validateScopes: true);
        using var scope = provider.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<IEmailSender>();

        var message = new EmailMessage
        {
            To = recipient,
            Subject = ResendTestData.Live.Subject,
            TextBody = ResendTestData.Live.TextBody,
            HtmlBody = ResendTestData.Live.HtmlBody,
            IdempotencyKey = $"{ResendTestData.Live.KeyPrefix}/{Guid.CreateVersion7()}",
        };

        var act = () => sender.SendAsync(message, CancellationToken.None);

        await act.Should().NotThrowAsync();
    }

    private static string ReadVariable(string name)
    {
        var value = Environment.GetEnvironmentVariable(name);
        value.Should().NotBeNullOrWhiteSpace(because: $"set {name} to run the live check");

        return value;
    }
}
