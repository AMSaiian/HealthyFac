using System.Diagnostics;
using HealthyFac.Shared.Application.Observability;
using HealthyFac.Shared.Infrastructure.Email;
using HealthyFac.Shared.Infrastructure.Email.Smtp;
using HealthyFac.Shared.IntegrationTests.Email.Data;
using HealthyFac.Shared.IntegrationTests.Email.Smtp.Data;
using HealthyFac.Testing.Features;
using HealthyFac.Testing.Tracing;
using Microsoft.Extensions.Logging.Abstractions;

namespace HealthyFac.Shared.IntegrationTests.Email.Smtp;

[Feature(TestFeatures.Companies)]
public sealed class SmtpEmailSenderTests(MailpitFixture fixture) : IClassFixture<MailpitFixture>
{
    private readonly MailpitFixture _fixture = fixture;

    [Fact]
    public async Task SendAsync_WithMailpit_WritesSendSpanWithMailKitChildren()
    {
        using var capture = new SpanCapture(
            ObservabilityConstants.Sources.Email,
            MailKit.Telemetry.SmtpClient.ActivitySourceName);

        using var parent = new Activity(EmailTestData.ParentName).Start();

        await _fixture.EmailSender.SendAsync(
            EmailTestData.MessageFor(EmailTestData.SpanRecipient),
            CancellationToken.None);

        var spans = capture.Spans.Where(span => span.TraceId == parent.TraceId).ToList();

        var send = spans.Should()
            .ContainSingle(span => span.OperationName == ObservabilityConstants.Spans.EmailSend)
            .Subject;

        var children = spans.Where(span => span.ParentId == send.Id).ToList();

        var tagValues = spans
            .SelectMany(span => span.TagObjects)
            .Select(tag => tag.Value?.ToString() ?? string.Empty)
            .ToList();

        send.Status.Should().Be(ActivityStatusCode.Ok);
        children.Should().NotBeEmpty();
        children.Should().OnlyContain(span => span.Source.Name == MailKit.Telemetry.SmtpClient.ActivitySourceName);
        tagValues.Should().NotContain(value => value.Contains(EmailTestData.SpanRecipient));
    }

    [Fact]
    public async Task SendAsync_WithMessage_DeliversToMailpitWithBothBodies()
    {
        await _fixture.EmailSender.SendAsync(EmailTestData.Message, CancellationToken.None);

        var messages = await _fixture.Server.GetMessagesAsync();
        var message = messages.Should().ContainSingle(stored => stored.To.Contains(EmailTestData.Recipient)).Subject;
        var text = await _fixture.Server.GetMessageTextAsync(message.Id);
        var html = await _fixture.Server.GetMessageHtmlAsync(message.Id);

        message.To.Should().ContainSingle().Which.Should().Be(EmailTestData.Recipient);
        message.Subject.Should().Be(EmailTestData.Subject);
        text.Should().Contain(EmailTestData.TextBody);
        html.Should().Contain(EmailTestData.HtmlBody);
    }

    [Fact]
    public async Task SendAsync_WithEmailOptions_SendsFromConfiguredSender()
    {
        await _fixture.EmailSender.SendAsync(
            EmailTestData.MessageFor(EmailTestData.FromCheckRecipient), CancellationToken.None);

        var messages = await _fixture.Server.GetMessagesAsync();

        var message = messages.Should()
            .ContainSingle(stored => stored.To.Contains(EmailTestData.FromCheckRecipient))
            .Subject;

        message.FromAddress.Should().Be(EmailTestData.FromAddress);
        message.FromName.Should().Be(EmailTestData.FromName);
    }

    [Fact]
    public async Task SendAsync_WithoutTls_FailsAgainstMailpit()
    {
        var sender = CreateSender(
            new SmtpOptions
            {
                Host = _fixture.Server.SmtpHost,
                Port = _fixture.Server.SmtpPort,
                Security = SmtpSecurity.None,
                TimeoutSeconds = EmailConstants.Timeout.MinSeconds,
            });

        var act = () => sender.SendAsync(
            EmailTestData.MessageFor(EmailTestData.PlainRecipient),
            CancellationToken.None);

        await act.Should().ThrowAsync<TimeoutException>();
        var messages = await _fixture.Server.GetMessagesAsync();

        messages.Should().NotContain(stored => stored.To.Contains(EmailTestData.PlainRecipient));
    }

    [Fact]
    public async Task SendAsync_WithRevocationCheck_FailsOnMkcertCertificate()
    {
        var sender = CreateSender(
            new SmtpOptions
            {
                Host = _fixture.Server.SmtpHost,
                Port = _fixture.Server.SmtpPort,
                Security = SmtpSecurity.SslOnConnect,
            });

        var act = () => sender.SendAsync(
            EmailTestData.MessageFor(EmailTestData.RevocationRecipient),
            CancellationToken.None);

        await act.Should().ThrowAsync<Exception>().WithMessage("*revocation*");
        var messages = await _fixture.Server.GetMessagesAsync();

        messages.Should().NotContain(stored => stored.To.Contains(EmailTestData.RevocationRecipient));
    }

    private static SmtpEmailSender CreateSender(SmtpOptions smtp) =>
        SmtpSenders.Create(smtp, NullLogger<SmtpEmailSender>.Instance);
}
