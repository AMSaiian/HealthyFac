namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record CountSummary
{
    public required bool IsAvailable { get; init; }

    public int? Count { get; init; }
}
