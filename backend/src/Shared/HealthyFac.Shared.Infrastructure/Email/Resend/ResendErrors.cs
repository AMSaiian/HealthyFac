namespace HealthyFac.Shared.Infrastructure.Email.Resend;

public static class ResendErrors
{
    public static TimeoutException TimedOut(int seconds, Exception innerException) =>
        new($"The Resend API did not answer within {seconds} seconds.", innerException);
}
