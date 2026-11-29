namespace HealthyFac.Gateway.Web.Composition.Home.Summary;

public sealed record HomeSummaryResponse
{
    public MyDaySummary? MyDay { get; init; }

    public CaseSummary? Cases { get; init; }

    public DraftSummary? Drafts { get; init; }

    public MachineSummary? Machines { get; init; }
}
