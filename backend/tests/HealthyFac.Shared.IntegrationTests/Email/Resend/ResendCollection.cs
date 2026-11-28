using HealthyFac.Shared.IntegrationTests.Email.Resend.Data;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend;

[CollectionDefinition(Name)]
public sealed class ResendCollection : ICollectionFixture<ResendFixture>
{
    public const string Name = "Resend";
}
