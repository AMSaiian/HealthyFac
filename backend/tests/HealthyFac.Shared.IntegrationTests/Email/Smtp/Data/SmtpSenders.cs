using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Smtp;
using HealthyFac.Shared.IntegrationTests.Email.Data;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace HealthyFac.Shared.IntegrationTests.Email.Smtp.Data;

/// <summary>
/// Builds a <see cref="SmtpEmailSender"/> outside the container of <see cref="MailpitFixture"/>, for the tests that
/// need their own SMTP settings. Every sender sends from the test sender of <see cref="EmailTestData"/>.
/// </summary>
public static class SmtpSenders
{
    /// <summary>Creates a sender with the given SMTP settings and the test sender address.</summary>
    /// <param name="smtp">The SMTP settings of the test.</param>
    /// <param name="logger">The logger of the sender.</param>
    /// <returns>The sender.</returns>
    public static SmtpEmailSender Create(SmtpOptions smtp, ILogger<SmtpEmailSender> logger) =>
        new(
            Options.Create(smtp),
            Options.Create(
                new EmailOptions { FromAddress = EmailTestData.FromAddress, FromName = EmailTestData.FromName }),
            logger);
}
