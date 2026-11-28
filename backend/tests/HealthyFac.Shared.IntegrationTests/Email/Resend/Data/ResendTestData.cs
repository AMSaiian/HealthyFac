using System.Net;
using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.IntegrationTests.Email.Data;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend.Data;

public static class ResendTestData
{
    public const string FromAddress = "onboarding@resend.dev";
    public const string ApiToken = "re_test_token";
    public const int TimeoutSeconds = 30;
    public const string Recipient = "invitee@example.test";
    public const string IdempotencyKey = "employee-invite/42/638000000000000000";
    public const string EmailsPath = "/emails";
    public const string IdempotencyHeader = "Idempotency-Key";
    public const string SentId = "4ef9a417-02e9-4d39-ad75-9611e0fcc33c";
    public const string ExpectedFrom = $"{EmailTestData.FromName} <{FromAddress}>";
    public const string ExpectedAuthorization = $"Bearer {ApiToken}";
    public const string HttpSourceName = "System.Net.Http";

    public static readonly TimeSpan StallAdvance = TimeSpan.FromSeconds(TimeoutSeconds);
    public static readonly TimeSpan RequestWaitTimeout = TimeSpan.FromSeconds(seconds: 30);

    public static TheoryData<HttpStatusCode> ErrorStatuses =>
    [
        HttpStatusCode.UnprocessableEntity,
        HttpStatusCode.TooManyRequests,
        HttpStatusCode.InternalServerError,
    ];

    public static EmailMessage Message => EmailTestData.MessageFor(Recipient);

    public static EmailMessage MessageWithKey => Message with { IdempotencyKey = IdempotencyKey };

    public static class Live
    {
        public const string ApiKeyVariable = "RESEND_API_KEY";
        public const string RecipientVariable = "RESEND_LIVE_TO";
        public const string FromAddressVariable = "EMAIL_FROM_ADDRESS";
        public const string FromName = "HealthyFac";
        public const string Subject = "HealthyFac Resend live check";
        public const string TextBody = "This is the live check of the HealthyFac Resend sender.";
        public const string HtmlBody = "<p>This is the live check of the <b>HealthyFac</b> Resend sender.</p>";
        public const string KeyPrefix = "live-check";
    }
}
