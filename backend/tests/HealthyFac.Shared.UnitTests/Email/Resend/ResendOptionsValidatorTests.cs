using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.UnitTests.Email.Resend.Data;
using HealthyFac.Testing.Features;

namespace HealthyFac.Shared.UnitTests.Email.Resend;

[Feature(TestFeatures.Companies)]
public sealed class ResendOptionsValidatorTests
{
    private readonly ResendOptionsValidator _validator = new();

    [Theory]
    [MemberData(
        nameof(ResendOptionsValidatorTestData.ValidOptions),
        MemberType = typeof(ResendOptionsValidatorTestData)
    )]
    public void Validate_WithValidOptions_IsValid(ResendOptions options)
    {
        var result = _validator.Validate(options);

        result.IsValid.Should().BeTrue();
        result.Errors.Should().BeEmpty();
    }

    [Theory]
    [MemberData(
        nameof(ResendOptionsValidatorTestData.InvalidOptionsWithExpectedError),
        MemberType = typeof(ResendOptionsValidatorTestData)
    )]
    public void Validate_WithInvalidOptions_ReportsExpectedError(ResendOptions options, string expectedErrorMessage)
    {
        var result = _validator.Validate(options);

        result.IsValid.Should().BeFalse();
        result.Errors.Should().ContainSingle(error => error.ErrorMessage == expectedErrorMessage);
    }
}
