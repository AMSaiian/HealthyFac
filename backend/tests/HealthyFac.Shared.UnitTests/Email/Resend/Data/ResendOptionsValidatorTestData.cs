using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Resend;

namespace HealthyFac.Shared.UnitTests.Email.Resend.Data;

public static class ResendOptionsValidatorTestData
{
    private const string ApiToken = "re_test_token";

    public static TheoryData<ResendOptions> ValidOptions =>
    [
        CreateOptions(),
        CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MinSeconds }),
        CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MaxSeconds }),
    ];

    public static TheoryData<ResendOptions, string> InvalidOptionsWithExpectedError => new()
    {
        {
            CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MinSeconds - 1 }),
            EmailValidationMessages.TimeoutOutOfRange
        },
        {
            CreateOptions(options => options with { TimeoutSeconds = EmailConstants.Timeout.MaxSeconds + 1 }),
            EmailValidationMessages.TimeoutOutOfRange
        },
    };

    private static ResendOptions CreateOptions(Func<ResendOptions, ResendOptions>? change = null)
    {
        var options = new ResendOptions { ApiToken = ApiToken };

        return change is null ? options : change(options);
    }
}
