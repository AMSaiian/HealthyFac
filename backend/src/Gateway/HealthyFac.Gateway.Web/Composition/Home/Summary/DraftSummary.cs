namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record DraftSummary
{
    public CountSummary? WorkOrderDrafts { get; init; }

    public CountSummary? MachinesWithDrafts { get; init; }
}
