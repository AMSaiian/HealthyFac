using HealthyFac.Gateway.Web.Composition.Drafts;
using HealthyFac.Gateway.Web.RateLimiting;
using HealthyFac.Shared.Web.CrossOrigin;
using Microsoft.AspNetCore.Mvc;

namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// Maps the composed home endpoint: the summary of the modules that the person can read.
/// </summary>
public static class HomeCompositionEndpoints
{
    extension(IEndpointRouteBuilder app)
    {
        /// <summary>
        /// Maps the composed home summary. Call it before <c>MapReverseProxy</c>.
        /// </summary>
        /// <returns>The <see cref="IEndpointRouteBuilder"/> instance for chained configuration.</returns>
        public IEndpointRouteBuilder MapHomeCompositionEndpoints()
        {
            app.MapGet(HomeCompositionRoutes.Summary, GetSummaryAsync)
                .RequireCors(CorsConstants.PolicyName)
                .RequireAuthorization(GatewayConstants.AuthenticatedPolicyName)
                .RequireRateLimiting(RateLimitPolicyNames.Default);

            return app;
        }
    }

    private static Task<IResult> GetSummaryAsync(
        [FromRoute(Name = DraftCompositionRoutes.VersionParameter)] string version,
        [FromQuery(Name = HomeCompositionRoutes.DateParameter)]
        string? date,
        HttpContext context,
        HomeSummaryComposer composer,
        CancellationToken cancellationToken
    ) => composer.ComposeAsync(version, date, context, cancellationToken);
}
