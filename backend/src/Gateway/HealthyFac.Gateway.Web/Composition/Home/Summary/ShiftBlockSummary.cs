namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record ShiftBlockSummary
{
    public required string StartLocal { get; init; }

    public required string EndLocal { get; init; }
}
