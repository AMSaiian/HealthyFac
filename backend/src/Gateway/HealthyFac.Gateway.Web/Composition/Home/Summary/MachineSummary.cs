namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record MachineSummary
{
    public required bool IsAvailable { get; init; }

    public int? OperationalCount { get; init; }

    public int? InMaintenanceCount { get; init; }

    public int? OutOfServiceCount { get; init; }
}
