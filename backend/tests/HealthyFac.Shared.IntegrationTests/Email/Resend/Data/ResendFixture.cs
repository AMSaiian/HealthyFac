using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.IntegrationTests.Email.Data;
using HealthyFac.Testing.Resetting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Time.Testing;
using Resend;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend.Data;

public sealed class ResendFixture : IAsyncLifetime, IResetBeforeEachTest
{
    private ServiceProvider _services = null!;

    public FakeResendApi Api { get; private set; } = null!;

    public FakeTimeProvider TimeProvider { get; } = new();

    public IServiceScopeFactory ScopeFactory => _services.GetRequiredService<IServiceScopeFactory>();

    public async ValueTask InitializeAsync()
    {
        Api = await FakeResendApi.StartAsync();

        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(
                new Dictionary<string, string?>
                {
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.Provider)}"] = nameof(EmailProvider.Resend),
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromAddress)}"] = ResendTestData.FromAddress,
                    [$"{EmailOptions.SectionName}:{nameof(EmailOptions.FromName)}"] = EmailTestData.FromName,
                    [$"{ResendOptions.SectionName}:{nameof(ResendOptions.ApiToken)}"] = ResendTestData.ApiToken,
                    [$"{ResendOptions.SectionName}:{nameof(ResendOptions.TimeoutSeconds)}"] =
                        ResendTestData.TimeoutSeconds.ToString(),
                })
            .Build();

        var services = new ServiceCollection();
        services.AddLogging();
        services.AddSingleton<TimeProvider>(TimeProvider);
        services.AddEmail(configuration);
        services.PostConfigure<ResendClientOptions>(options => options.ApiUrl = Api.BaseAddress.ToString());
        _services = services.BuildServiceProvider(validateScopes: true);
    }

    public ValueTask ResetAsync()
    {
        Api.Reset();

        return ValueTask.CompletedTask;
    }

    public async ValueTask DisposeAsync()
    {
        await _services.DisposeAsync();
        await Api.DisposeAsync();
    }
}
