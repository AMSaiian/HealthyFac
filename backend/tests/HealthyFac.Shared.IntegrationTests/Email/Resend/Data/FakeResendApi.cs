using System.Collections.Concurrent;
using System.Net;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;

namespace HealthyFac.Shared.IntegrationTests.Email.Resend.Data;

/// <summary>
/// A fake of the Resend API on the loopback address. It records each <c>POST /emails</c> request and answers with the
/// configured status, or never answers (the stall mode), so a test reaches a timeout that the real API cannot give.
/// </summary>
public sealed class FakeResendApi : IAsyncDisposable
{
    private const string LoopbackUrl = "http://127.0.0.1:0";
    private const string AnswerFormat = "{{\"id\":\"{0}\"}}";

    private readonly WebApplication _app;
    private readonly ConcurrentQueue<FakeResendRequest> _requests = new();

    private SemaphoreSlim _arrivals = new(initialCount: 0);
    private HttpStatusCode _status = HttpStatusCode.OK;
    private bool _isStalled;

    private FakeResendApi(WebApplication app, Uri baseAddress)
    {
        _app = app;
        BaseAddress = baseAddress;
    }

    public Uri BaseAddress { get; }

    public IReadOnlyList<FakeResendRequest> Requests => [.. _requests];

    public static async Task<FakeResendApi> StartAsync()
    {
        var builder = WebApplication.CreateSlimBuilder();
        builder.WebHost.UseUrls(LoopbackUrl);
        var app = builder.Build();
        FakeResendApi? api = null;

        app.MapPost(
            ResendTestData.EmailsPath,
            async (HttpContext context) =>
            {
                using var reader = new StreamReader(context.Request.Body);
                var body = await reader.ReadToEndAsync();

                return await api!.HandleAsync(context, body);
            });

        await app.StartAsync();

        var address = app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!
            .Addresses.Single();

        api = new FakeResendApi(app, new Uri(address));

        return api;
    }

    public async Task WaitForRequestAsync()
    {
        var hasArrived = await _arrivals.WaitAsync(ResendTestData.RequestWaitTimeout);

        hasArrived.Should().BeTrue(because: "the Resend request must reach the fake API");
    }

    public void RespondWith(HttpStatusCode status) => _status = status;

    public void Stall() => _isStalled = true;

    public void Reset()
    {
        _requests.Clear();
        _arrivals = new SemaphoreSlim(initialCount: 0);
        _status = HttpStatusCode.OK;
        _isStalled = false;
    }

    public async ValueTask DisposeAsync() => await _app.DisposeAsync();

    private async Task<IResult> HandleAsync(HttpContext context, string body)
    {
        var headers = context.Request.Headers;

        _requests.Enqueue(
            new FakeResendRequest(
                headers.Authorization.ToString(),
                headers.TryGetValue(ResendTestData.IdempotencyHeader, out var key) ? key.ToString() : null,
                body));

        _arrivals.Release();

        if (_isStalled)
        {
            await Task.Delay(Timeout.Infinite, context.RequestAborted);
        }

        var json = string.Format(AnswerFormat, ResendTestData.SentId);

        return Results.Content(json, contentType: "application/json", statusCode: (int)_status);
    }
}

/// <summary>
/// One request that the fake Resend API received.
/// </summary>
/// <param name="Authorization">The <c>Authorization</c> header value.</param>
/// <param name="IdempotencyKey">The <c>Idempotency-Key</c> header value, or <see langword="null"/> when absent.</param>
/// <param name="Body">The JSON body as text.</param>
public sealed record FakeResendRequest(string Authorization, string? IdempotencyKey, string Body);
