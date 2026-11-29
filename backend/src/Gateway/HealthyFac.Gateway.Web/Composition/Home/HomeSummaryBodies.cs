using System.Text.Json.Nodes;
using HealthyFac.Gateway.Web.Composition.Machines;

namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// Builds the search bodies of the summary calls. Each body asks for one row, because the summary reads only the
/// <c>totalCount</c> of the answer.
/// </summary>
public static class HomeSummaryBodies
{
    private const string OffsetProperty = "offset";
    private const string LimitProperty = "limit";
    private const string FilterProperty = "filter";
    private const string StatesProperty = "states";
    private const string SeveritiesProperty = "severities";
    private const string ValuesProperty = "values";
    private const string OpenCaseState = "open";
    private const string AlarmSeverity = "alarm";
    private const string PendingDraftState = "pending";

    /// <summary>The body of the search for open cases.</summary>
    public static JsonObject OpenCases() => Page(new JsonObject { [StatesProperty] = Values(OpenCaseState) });

    /// <summary>The body of the search for open cases with the severity alarm.</summary>
    public static JsonObject AlarmCases() =>
        Page(new JsonObject { [StatesProperty] = Values(OpenCaseState), [SeveritiesProperty] = Values(AlarmSeverity) });

    /// <summary>The body of the search for pending work order drafts.</summary>
    public static JsonObject PendingWorkOrderDrafts() =>
        Page(new JsonObject { [StatesProperty] = Values(PendingDraftState) });

    /// <summary>The body of the search for machines that have pending drafts.</summary>
    /// <param name="machineIds">The machines that Telemetry counts with a pending definition draft.</param>
    public static JsonObject MachinesWithDrafts(IEnumerable<string> machineIds) =>
        Page(
            new JsonObject
            {
                [PendingDraftCounts.HasPendingDraftsFilterProperty] = true,
                [PendingDraftCounts.MachineIdsFilterProperty] =
                    new JsonArray([.. machineIds.Select(id => JsonValue.Create(id))]),
            });

    /// <summary>The body of the search for the machines in one state.</summary>
    /// <param name="state">The machine state code.</param>
    public static JsonObject MachinesInState(string state) => Page(new JsonObject { [StatesProperty] = Values(state) });

    private static JsonObject Page(JsonObject filter) =>
        new() { [OffsetProperty] = 0, [LimitProperty] = 1, [FilterProperty] = filter };

    private static JsonObject Values(string value) => new() { [ValuesProperty] = new JsonArray(value) };
}
