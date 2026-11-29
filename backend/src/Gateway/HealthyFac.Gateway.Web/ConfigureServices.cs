using HealthyFac.Gateway.Web.Composition;
using HealthyFac.Gateway.Web.Composition.Drafts;
using HealthyFac.Gateway.Web.Composition.Drafts.AttemptDrafts;
using HealthyFac.Gateway.Web.Composition.Drafts.Search;
using HealthyFac.Gateway.Web.Composition.Home;
using HealthyFac.Gateway.Web.Composition.Machines;
using HealthyFac.Gateway.Web.Proxy;
using HealthyFac.Gateway.Web.RateLimiting;
using HealthyFac.Gateway.Web.Realtime;
using HealthyFac.Gateway.Web.Revocation;
using HealthyFac.Shared.Infrastructure.Caching.BreakerHealth;
using HealthyFac.Shared.Infrastructure.CurrentUser;
using HealthyFac.Shared.Infrastructure.Revocation;
using HealthyFac.Shared.Infrastructure.Time;
using HealthyFac.Shared.Web.Authentication;
using HealthyFac.Shared.Web.CrossOrigin;
using HealthyFac.Shared.Web.HealthChecks;
using HealthyFac.Shared.Web.Logging;
using HealthyFac.Shared.Web.Metrics;
using HealthyFac.Shared.Web.Proxy;
using HealthyFac.Shared.Web.Realtime;
using HealthyFac.Shared.Web.Tracing;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.Extensions.Options;
using StackExchange.Redis;
using Yarp.ReverseProxy.Transforms;
using Yarp.ReverseProxy.Transforms.Builder;
using IAvailableDestinationsPolicy = Yarp.ReverseProxy.Health.IAvailableDestinationsPolicy;

namespace HealthyFac.Gateway.Web;

/// <summary>
/// Configures dependency injection, middleware pipeline, and endpoint routing for the gateway.
/// </summary>
public static class ConfigureServices
{
    extension(IServiceCollection services)
    {
        /// <summary>
        /// Registers the reverse proxy, the Redis connection, rate limiting, error handling, and observability.
        /// </summary>
        /// <param name="configuration">The application <see cref="IConfiguration"/> instance containing
        /// settings.</param>
        /// <returns>The updated <see cref="IServiceCollection"/> instance for method chaining.</returns>
        public IServiceCollection AddGatewayServices(IConfiguration configuration)
        {
            services.AddServiceOptions(configuration);
            services.AddSharedTime();
            services.AddSharedForwardedHeaders(configuration);
            services.AddExceptionHandler<GatewayExceptionHandler>();
            services.AddProblemDetails();
            services.AddSharedCors(configuration);
            services.AddSharedRealtime(configuration);
            services.AddGatewaySecurity(configuration);
            services.AddGatewayRateLimiting(configuration);

            services.AddReverseProxy()
                .LoadFromConfig(configuration.GetSection(GatewayConstants.ReverseProxySection))
                .AddTransforms(RemoveActorHeaders);

            services.AddSingleton<IAvailableDestinationsPolicy, HealthyOnlyDestinationsPolicy>();
            services.AddSingleton<ProxyErrorMiddleware>();
            services.AddSingleton<DownstreamClient>();
            services.AddSingleton<MachineNameFiller>();
            services.AddSingleton<DraftSearchComposer>();
            services.AddSingleton<AttemptDraftsComposer>();
            services.AddSingleton<DraftDismissComposer>();
            services.AddSingleton<MachineSearchComposer>();
            services.AddSingleton<HomeSummaryComposer>();
            services.AddGatewayObservability(configuration);

            return services;
        }

        private IServiceCollection AddGatewaySecurity(IConfiguration configuration)
        {
            services.AddSharedJwtAuthentication(configuration);
            services.AddTokenRevocationStore();
            services.AddSingleton<IPostConfigureOptions<JwtBearerOptions>, RealtimeTokenReader>();
            services.AddSingleton<IConfigureOptions<WebSocketOptions>, WebSocketOriginOptionsSetup>();
            services.AddSingleton<RevocationCheckMiddleware>();

            services.AddAuthorizationBuilder()
                .SetAuthenticatedFallbackPolicy()
                .AddPolicy(GatewayConstants.AuthenticatedPolicyName, policy => policy.RequireAuthenticatedUser());

            return services;
        }

        private IServiceCollection AddGatewayObservability(IConfiguration configuration)
        {
            services.AddSharedLogging(configuration);
            services.AddSharedTracing(configuration);
            services.AddSharedMetrics(configuration);

            services.AddSharedHealthChecks(configuration)
                .AddRedis(
                    provider => provider.GetRequiredService<IConnectionMultiplexer>(),
                    HealthCheckConstants.RedisCheckName,
                    HealthStatus.Degraded,
                    [HealthCheckConstants.ReadyTag])
                .AddRedisBreakerHealthCheck([HealthCheckConstants.ReadyTag]);

            return services;
        }
    }

    extension(WebApplication app)
    {
        /// <summary>
        /// Configures the HTTP request pipeline and middleware components.
        /// </summary>
        /// <returns>The configured <see cref="WebApplication"/> instance.</returns>
        public WebApplication UseGatewayPipeline()
        {
            app.UseSharedHealthChecks();
            app.UseSharedForwardedHeaders();
            app.UseSharedRequestLogging();
            app.UseExceptionHandler();
            app.UseSharedCors();
            app.UseWebSockets();
            app.UseAuthentication();
            app.UseMiddleware<RevocationCheckMiddleware>();
            app.UseRateLimiter();
            app.UseAuthorization();

            return app;
        }
    }

    extension(IEndpointRouteBuilder app)
    {
        /// <summary>
        /// Maps the health endpoints and the reverse proxy routes.
        /// </summary>
        /// <returns>The <see cref="IEndpointRouteBuilder"/> instance for chained configuration.</returns>
        public IEndpointRouteBuilder MapGatewayEndpoints()
        {
            app.MapDraftCompositionEndpoints();
            app.MapMachineCompositionEndpoints();
            app.MapHomeCompositionEndpoints();
            app.MapRealtimeEndpoints();

            app.MapReverseProxy(proxy =>
            {
                proxy.UseMiddleware<ProxyErrorMiddleware>();
                proxy.UseLoadBalancing();
                proxy.UsePassiveHealthChecks();
            });

            return app;
        }
    }

    /// <summary>
    /// Removes the actor headers from every request that the gateway forwards. A service trusts these headers on a
    /// service token, so a client on the internet must never send them.
    /// </summary>
    /// <param name="context">The transform context of one route.</param>
    private static void RemoveActorHeaders(TransformBuilderContext context)
    {
        context.AddRequestHeaderRemove(ActorHeaderNames.ActorId);
        context.AddRequestHeaderRemove(ActorHeaderNames.CompanyId);
    }
}
