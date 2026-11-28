using System.Diagnostics;
using System.Net;
using System.Text.Json;
using HealthyFac.Shared.Application.Email;
using HealthyFac.Shared.Application.Observability;
using HealthyFac.Shared.Infrastructure.Email.Resend;
using HealthyFac.Shared.IntegrationTests.Email.Data;
using HealthyFac.Shared.IntegrationTests.Email.Resend.Data;
using HealthyFac.Testing.Features;
using HealthyFac.Testing.Tracing;
using Microsoft.Extensions.DependencyInjection;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend;

[Collection(ResendCollection.Name)]
[Feature(TestFeatures.Companies)]
public sealed class ResendEmailSenderTests(ResendFixture fixture)
{
    private readonly ResendFixture _fixture = fixture;

    [Fact]
    public async Task SendAsync_WithMessage_PostsTokenAndBody()
    {
        await SendAsync(ResendTestData.Message, CancellationToken.None);

        var request = _fixture.Api.Requests.Should().ContainSingle().Subject;
        using var body = JsonDocument.Parse(request.Body);
        var root = body.RootElement;

        request.Authorization.Should().Be(ResendTestData.ExpectedAuthorization);
        root.GetProperty("from").GetString().Should().Be(ResendTestData.ExpectedFrom);

        root.GetProperty("to")
            .EnumerateArray()
            .Select(item => item.GetString())
            .Should()
            .Equal(ResendTestData.Recipient);

        root.GetProperty("subject").GetString().Should().Be(EmailTestData.Subject);
        root.GetProperty("html").GetString().Should().Be(EmailTestData.HtmlBody);
        root.GetProperty("text").GetString().Should().Be(EmailTestData.TextBody);
    }

    [Fact]
    public async Task SendAsync_WithIdempotencyKey_SendsTheKeyHeader()
    {
        await SendAsync(ResendTestData.MessageWithKey, CancellationToken.None);

        _fixture.Api.Requests.Should().ContainSingle().Which.IdempotencyKey.Should().Be(ResendTestData.IdempotencyKey);
    }

    [Fact]
    public async Task SendAsync_WithoutIdempotencyKey_SendsNoKeyHeader()
    {
        await SendAsync(ResendTestData.Message, CancellationToken.None);

        _fixture.Api.Requests.Should().ContainSingle().Which.IdempotencyKey.Should().BeNull();
    }

    [Theory]
    [MemberData(nameof(ResendTestData.ErrorStatuses), MemberType = typeof(ResendTestData))]
    public async Task SendAsync_WhenApiAnswersError_ThrowsAndMarksSpanError(HttpStatusCode status)
    {
        using var capture = new SpanCapture(ObservabilityConstants.Sources.Email);
        using var parent = new Activity(EmailTestData.ParentName).Start();
        _fixture.Api.RespondWith(status);

        var act = () => SendAsync(ResendTestData.Message, CancellationToken.None);

        await act.Should().ThrowAsync<Exception>();
        var spans = capture.Spans.Where(span => span.TraceId == parent.TraceId).ToList();

        spans.Should().ContainSingle().Which.Status.Should().Be(ActivityStatusCode.Error);
    }

    [Fact]
    public async Task SendAsync_WhenApiStalls_ThrowsTimeoutAfterTimeoutSeconds()
    {
        _fixture.Api.Stall();
        var send = SendAsync(ResendTestData.Message, CancellationToken.None);
        await _fixture.Api.WaitForRequestAsync();

        _fixture.TimeProvider.Advance(ResendTestData.StallAdvance);

        var act = () => send;

        await act.Should()
            .ThrowAsync<TimeoutException>()
            .WithMessage(
                ResendErrors.TimedOut(ResendTestData.TimeoutSeconds, new OperationCanceledException()).Message);
    }

    [Fact]
    public async Task SendAsync_WhenCallerCancels_ThrowsCanceledWithoutSpanError()
    {
        using var capture = new SpanCapture(ObservabilityConstants.Sources.Email);
        using var parent = new Activity(EmailTestData.ParentName).Start();
        using var cancellation = new CancellationTokenSource();
        _fixture.Api.Stall();
        var send = SendAsync(ResendTestData.Message, cancellation.Token);
        await _fixture.Api.WaitForRequestAsync();

        await cancellation.CancelAsync();

        var act = () => send;

        await act.Should().ThrowAsync<OperationCanceledException>();
        var spans = capture.Spans.Where(span => span.TraceId == parent.TraceId).ToList();

        spans.Should().ContainSingle().Which.Status.Should().NotBe(ActivityStatusCode.Error);
    }

    [Fact]
    public async Task SendAsync_WhenApiAccepts_WritesSuccessSpanWithHttpChild()
    {
        using var capture = new SpanCapture(ObservabilityConstants.Sources.Email, ResendTestData.HttpSourceName);
        using var parent = new Activity(EmailTestData.ParentName).Start();

        await SendAsync(ResendTestData.MessageWithKey, CancellationToken.None);

        var spans = capture.Spans.Where(span => span.TraceId == parent.TraceId).ToList();

        var send = spans.Should()
            .ContainSingle(span => span.OperationName == ObservabilityConstants.Spans.EmailSend)
            .Subject;

        var http = spans.Should().ContainSingle(span => span.Source.Name == ResendTestData.HttpSourceName).Subject;

        var tagValues = spans
            .SelectMany(span => span.TagObjects)
            .Select(tag => tag.Value?.ToString() ?? string.Empty)
            .ToList();

        send.Status.Should().Be(ActivityStatusCode.Ok);
        http.ParentSpanId.Should().Be(send.SpanId);
        tagValues.Should().NotContain(value => value.Contains(ResendTestData.Recipient));
        tagValues.Should().NotContain(value => value.Contains(ResendTestData.IdempotencyKey));
        tagValues.Should().NotContain(value => value.Contains(ResendTestData.ApiToken));
    }

    private async Task SendAsync(EmailMessage message, CancellationToken cancellationToken)
    {
        using var scope = _fixture.ScopeFactory.CreateScope();
        var sender = scope.ServiceProvider.GetRequiredService<IEmailSender>();

        await sender.SendAsync(message, cancellationToken);
    }
}
