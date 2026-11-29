using System.Net;

namespace HealthyFac.Shared.Infrastructure.Email;

/// <summary>
/// Defines the validator messages for the email configuration.
/// </summary>
public static class EmailValidationMessages
{
    public const string ApiTokenRequired = "The Resend API token is required.";

    public static readonly string TimeoutOutOfRange =
        $"The email timeout must be from {EmailConstants.Timeout.MinSeconds} "
        + $"to {EmailConstants.Timeout.MaxSeconds} seconds.";

    public static class Smtp
    {
        public const string HostRequired = "The SMTP host is required.";

        public const string CredentialsIncomplete =
            "The SMTP user name and password must both be set or both be empty.";

        public static readonly string PortOutOfRange =
            $"The SMTP port must be from {IPEndPoint.MinPort} to {IPEndPoint.MaxPort}.";
    }

    public static class Sender
    {
        public const string FromAddressInvalid = "The email from address must be a valid email address.";

        public static readonly string ProviderRequired =
            $"The email provider is required: {nameof(EmailProvider.Smtp)} or {nameof(EmailProvider.Resend)}.";
    }
}
