using System.Text.Json.Nodes;

namespace HealthyFac.Gateway.Web.Composition.Machines;

/// <summary>
/// Reads the Telemetry answer with the pending definition draft count of each machine, and names the Core machine
/// filter that carries the machines with a pending draft. The machine grid and the home summary both use it.
/// </summary>
internal static class PendingDraftCounts
{
    /// <summary>The name of the Core machine filter that lists the machines with a pending definition draft.</summary>
    public const string MachineIdsFilterProperty = "pendingDefinitionDraftMachineIds";

    /// <summary>The name of the Core machine filter that selects the machines with a pending draft.</summary>
    public const string HasPendingDraftsFilterProperty = "hasPendingDrafts";

    private const string CountsProperty = "counts";
    private const string MachineIdProperty = "machineId";
    private const string CountProperty = "count";

    /// <summary>
    /// Reads the counts of a Telemetry answer.
    /// </summary>
    /// <param name="result">The answer of the Telemetry call.</param>
    /// <returns>The machine ID and the count of each item that holds both, or <see langword="null"/> when the call
    /// failed or its body is not an object with a <c>counts</c> list. An item without a text <c>machineId</c> or a
    /// whole <c>count</c> is skipped.</returns>
    public static IReadOnlyList<(string MachineId, int Count)>? Read(DownstreamResult result)
    {
        if (result is not DownstreamResult.Success { Body: JsonObject body }
            || body[CountsProperty] is not JsonArray items)
        {
            return null;
        }

        var counts = new List<(string MachineId, int Count)>();

        foreach (var item in items.OfType<JsonObject>())
        {
            if (item[MachineIdProperty] is JsonValue idValue
                && idValue.TryGetValue<string>(out var machineId)
                && item[CountProperty] is JsonValue countValue
                && countValue.TryGetValue<int>(out var count))
            {
                counts.Add((machineId, count));
            }
        }

        return counts;
    }
}
