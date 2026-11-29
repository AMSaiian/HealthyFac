namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record CaseSummary
{
    public required bool IsAvailable { get; init; }

    public int? OpenCount { get; init; }

    public int? OpenAlarmCount { get; init; }
}
