using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Infrastructure.Configuration;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.Infrastructure.Email.Smtp;
using HealthyFac.Shared.Infrastructure.Time;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;
using Resend;

namespace HealthyFac.Shared.Infrastructure.Email;

/// <summary>
/// Provides extension methods for registering an email provider.
/// </summary>
public static class EmailExtensions
{
    extension(IServiceCollection services)
    {
        /// <summary>
        /// Registers the validated <see cref="EmailOptions"/> and the one <see cref="IEmailSender"/> that
        /// <see cref="EmailOptions.Provider"/> names, together with the options of that sender only. The provider
        /// value picks the sender: the options of the other provider are neither read nor validated. A missing
        /// provider registers no sender, and the validation of <see cref="EmailOptions"/> fails at start.
        /// </summary>
        /// <remarks>
        /// A provider name that is not an <see cref="EmailProvider"/> fails the configuration binder at registration.
        /// The Resend client turns off the default <see cref="HttpClient.Timeout"/> of 100 seconds, which would cut a
        /// <see cref="ResendOptions.TimeoutSeconds"/> above 100: only that setting limits the call. The client hides
        /// every header value in its logs (<c>Authorization</c> holds the token, <c>Idempotency-Key</c> the invite ID);
        /// a header list would hide only the listed headers.
        /// </remarks>
        /// <param name="configuration">The application <see cref="IConfiguration"/> instance.</param>
        /// <returns>The updated <see cref="IServiceCollection"/> instance for method chaining.</returns>
        public IServiceCollection AddEmail(IConfiguration configuration)
        {
            services.AddValidatedOptions<EmailOptions, EmailOptionsValidator>(EmailOptions.SectionName, configuration);

            var provider = configuration
                .GetSection(EmailOptions.SectionName)
                .GetValue<EmailProvider?>(nameof(EmailOptions.Provider));

            switch (provider)
            {
                case EmailProvider.Smtp:
                    services.AddValidatedOptions<SmtpOptions, SmtpOptionsValidator>(
                        SmtpOptions.SectionName, configuration);

                    services.AddTransient<IEmailSender, SmtpEmailSender>();

                    break;
                case EmailProvider.Resend:
                    services.AddValidatedOptions<ResendOptions, ResendOptionsValidator>(
                        ResendOptions.SectionName, configuration);

                    services.AddOptions<ResendClientOptions>()
                        .Configure<IOptions<ResendOptions>>((client, resend) =>
                            client.ApiToken = resend.Value.ApiToken);

                    services.AddHttpClient<IResend, ResendClient>()
                        .ConfigureHttpClient(client => client.Timeout = Timeout.InfiniteTimeSpan)
                        .RedactLoggedHeaders(_ => true);

                    services.AddSharedTime();
                    services.AddTransient<IEmailSender, ResendEmailSender>();

                    break;
            }

            return services;
        }
    }
}
