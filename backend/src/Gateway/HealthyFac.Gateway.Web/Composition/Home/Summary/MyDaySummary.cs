namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record MyDaySummary
{
    public required bool IsAvailable { get; init; }

    public string? EmployeeId { get; init; }

    public IReadOnlyList<ShiftBlockSummary>? Blocks { get; init; }

    public int? WorkOrderCount { get; init; }

    public int? DelayedWorkOrderCount { get; init; }
}
