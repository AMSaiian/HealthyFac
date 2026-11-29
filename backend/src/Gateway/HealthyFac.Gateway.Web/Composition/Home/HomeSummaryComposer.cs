using System.Globalization;
using System.Net;
using System.Text.Json.Nodes;
using HealthyFac.Gateway.Web.Composition.Home.Summary;
using HealthyFac.Gateway.Web.Composition.Machines;
using HealthyFac.Shared.Web.Authentication;

namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// Composes the home summary: one part for each module that the token allows. It makes up to 7 Core calls, 2
/// Insights calls, and 1 Telemetry call, which is the one exception to "at most one call to each source". A part
/// whose call fails is unavailable, and the status stays <c>200</c>, because the page shows the other parts.
/// </summary>
/// <param name="downstreamClient">Calls Core, Insights, and Telemetry.</param>
public sealed class HomeSummaryComposer(DownstreamClient downstreamClient)
{
    private const string IdProperty = "id";
    private const string BlocksProperty = "blocks";
    private const string WorkOrdersProperty = "workOrders";
    private const string StartLocalProperty = "startLocal";
    private const string EndLocalProperty = "endLocal";
    private const string IsDelayedProperty = "isDelayed";
    private const string TotalCountProperty = "totalCount";

    private readonly DownstreamClient _downstreamClient = downstreamClient;

    /// <summary>
    /// Composes the summary for a day.
    /// </summary>
    /// <param name="version">The API version of the request.</param>
    /// <param name="date">The day of the person in the form <c>yyyy-MM-dd</c>. The frontend sends it, because the
    /// Gateway does not know the zone of the company.</param>
    /// <param name="incoming">The request of the person.</param>
    /// <param name="cancellationToken">Cancels the calls.</param>
    /// <returns>The <c>400</c> result for an invalid date, else the summary.</returns>
    public async Task<IResult> ComposeAsync(
        string version,
        string? date,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        if (!DateOnly.TryParseExact(
            date, HomeCompositionRoutes.DateFormat, CultureInfo.InvariantCulture, DateTimeStyles.None, out _))
        {
            return ComposedResults.Validation(
                new Dictionary<string, string[]>
                {
                    [HomeCompositionRoutes.DateParameter] = [CompositionErrors.DateInvalid],
                });
        }

        var permissions = incoming.User.FindAll(KeycloakClaimTypes.Permissions)
            .Select(claim => claim.Value)
            .ToHashSet(StringComparer.Ordinal);

        var myDayTask = permissions.Contains(HomeSummaryPermissions.Records.ShiftsRead)
            ? ComposeMyDayAsync(version, date, incoming, cancellationToken)
            : Task.FromResult<MyDaySummary?>(result: null);

        var casesTask = permissions.Contains(HomeSummaryPermissions.Records.CasesRead)
            ? ComposeCasesAsync(version, incoming, cancellationToken)
            : Task.FromResult<CaseSummary?>(result: null);

        var draftsTask = ComposeDraftsAsync(version, permissions, incoming, cancellationToken);

        var machinesTask = permissions.Contains(HomeSummaryPermissions.Records.MachinesRead)
            ? ComposeMachinesAsync(version, incoming, cancellationToken)
            : Task.FromResult<MachineSummary?>(result: null);

        await Task.WhenAll(myDayTask, casesTask, draftsTask, machinesTask);

        return Results.Json(
            new HomeSummaryResponse
            {
                MyDay = await myDayTask,
                Cases = await casesTask,
                Drafts = await draftsTask,
                Machines = await machinesTask,
            });
    }

    private async Task<MyDaySummary?> ComposeMyDayAsync(
        string version,
        string date,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var employee = await _downstreamClient.SendAsync(
            ComposedClusters.Core,
            HttpMethod.Get,
            HomeCompositionRoutes.CoreCurrentEmployee(version),
            body: null,
            incoming,
            cancellationToken);

        if (employee is DownstreamResult.ClientError { Status: (int)HttpStatusCode.NotFound })
        {
            return null;
        }

        if (employee is not DownstreamResult.Success { Body: JsonObject employeeBody }
            || employeeBody[IdProperty] is not JsonValue idValue
            || !idValue.TryGetValue<string>(out var employeeId))
        {
            return new MyDaySummary { IsAvailable = false };
        }

        var schedule = await _downstreamClient.SendAsync(
            ComposedClusters.Core,
            HttpMethod.Get,
            HomeCompositionRoutes.CoreEmployeeSchedule(version, employeeId, date),
            body: null,
            incoming,
            cancellationToken);

        if (schedule is not DownstreamResult.Success { Body: JsonObject scheduleBody }
            || scheduleBody[BlocksProperty] is not JsonArray blocks
            || scheduleBody[WorkOrdersProperty] is not JsonArray workOrders)
        {
            return new MyDaySummary { IsAvailable = false };
        }

        var shiftBlocks = new List<ShiftBlockSummary>();

        foreach (var block in blocks.OfType<JsonObject>())
        {
            if (!TryReadText(block, StartLocalProperty, out var startLocal)
                || !TryReadText(block, EndLocalProperty, out var endLocal))
            {
                return new MyDaySummary { IsAvailable = false };
            }

            shiftBlocks.Add(new ShiftBlockSummary { StartLocal = startLocal, EndLocal = endLocal });
        }

        return new MyDaySummary
        {
            IsAvailable = true,
            EmployeeId = employeeId,
            Blocks = shiftBlocks,
            WorkOrderCount = workOrders.Count,
            DelayedWorkOrderCount = workOrders.OfType<JsonObject>().Count(IsDelayed),
        };
    }

    private async Task<CaseSummary?> ComposeCasesAsync(
        string version,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var openTask = CountAsync(
            ComposedClusters.Insights,
            HomeCompositionRoutes.InsightsCaseSearch(version),
            HomeSummaryBodies.OpenCases(),
            incoming,
            cancellationToken);

        var alarmTask = CountAsync(
            ComposedClusters.Insights,
            HomeCompositionRoutes.InsightsCaseSearch(version),
            HomeSummaryBodies.AlarmCases(),
            incoming,
            cancellationToken);

        var counts = await Task.WhenAll(openTask, alarmTask);

        return counts is [{ } openCount, { } alarmCount]
            ? new CaseSummary { IsAvailable = true, OpenCount = openCount, OpenAlarmCount = alarmCount }
            : new CaseSummary { IsAvailable = false };
    }

    private async Task<DraftSummary?> ComposeDraftsAsync(
        string version,
        HashSet<string> permissions,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var isWorkOrderDraftsAllowed = permissions.Contains(HomeSummaryPermissions.Drafts.WorkOrderDraftsRead)
            && permissions.Contains(HomeSummaryPermissions.Records.WorkOrdersRead);

        var isMachinesWithDraftsAllowed = permissions.Contains(HomeSummaryPermissions.Records.MachinesRead)
            && permissions.Contains(HomeSummaryPermissions.Drafts.DefinitionDraftsRead);

        if (!isWorkOrderDraftsAllowed && !isMachinesWithDraftsAllowed)
        {
            return null;
        }

        var workOrderDraftsTask = isWorkOrderDraftsAllowed
            ? ComposeWorkOrderDraftsAsync(version, incoming, cancellationToken)
            : Task.FromResult<CountSummary?>(result: null);

        var machinesWithDraftsTask = isMachinesWithDraftsAllowed
            ? ComposeMachinesWithDraftsAsync(version, incoming, cancellationToken)
            : Task.FromResult<CountSummary?>(result: null);

        await Task.WhenAll(workOrderDraftsTask, machinesWithDraftsTask);

        return new DraftSummary
        {
            WorkOrderDrafts = await workOrderDraftsTask,
            MachinesWithDrafts = await machinesWithDraftsTask,
        };
    }

    private async Task<CountSummary?> ComposeWorkOrderDraftsAsync(
        string version,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var count = await CountAsync(
            ComposedClusters.Core,
            HomeCompositionRoutes.CoreWorkOrderDraftSearch(version),
            HomeSummaryBodies.PendingWorkOrderDrafts(),
            incoming,
            cancellationToken);

        return ToCountSummary(count);
    }

    private async Task<CountSummary?> ComposeMachinesWithDraftsAsync(
        string version,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var pendingCounts = await _downstreamClient.SendAsync(
            ComposedClusters.Telemetry,
            HttpMethod.Get,
            MachineCompositionRoutes.TelemetryPendingCounts(version),
            body: null,
            incoming,
            cancellationToken);

        var pendingMachines = PendingDraftCounts.Read(pendingCounts);

        if (pendingMachines is null)
        {
            return ToCountSummary(count: null);
        }

        var machineIds = pendingMachines.Where(pending => pending.Count > 0).Select(pending => pending.MachineId);

        var machineCount = await CountAsync(
            ComposedClusters.Core,
            MachineCompositionRoutes.CoreMachineSearch(version),
            HomeSummaryBodies.MachinesWithDrafts(machineIds),
            incoming,
            cancellationToken);

        return ToCountSummary(machineCount);
    }

    private async Task<MachineSummary?> ComposeMachinesAsync(
        string version,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var counts = await Task.WhenAll(
            CountMachinesAsync(version, MachineStateCodes.Operational, incoming, cancellationToken),
            CountMachinesAsync(version, MachineStateCodes.InMaintenance, incoming, cancellationToken),
            CountMachinesAsync(version, MachineStateCodes.OutOfService, incoming, cancellationToken));

        return counts is [{ } operationalCount, { } inMaintenanceCount, { } outOfServiceCount]
            ? new MachineSummary
            {
                IsAvailable = true,
                OperationalCount = operationalCount,
                InMaintenanceCount = inMaintenanceCount,
                OutOfServiceCount = outOfServiceCount,
            }
            : new MachineSummary { IsAvailable = false };
    }

    private Task<int?> CountMachinesAsync(
        string version,
        string state,
        HttpContext incoming,
        CancellationToken cancellationToken
    ) =>
        CountAsync(
            ComposedClusters.Core,
            MachineCompositionRoutes.CoreMachineSearch(version),
            HomeSummaryBodies.MachinesInState(state),
            incoming,
            cancellationToken);

    private async Task<int?> CountAsync(
        string clusterId,
        string path,
        JsonObject body,
        HttpContext incoming,
        CancellationToken cancellationToken
    )
    {
        var result = await _downstreamClient.SendAsync(
            clusterId, HttpMethod.Post, path, body, incoming, cancellationToken);

        return result is DownstreamResult.Success { Body: JsonObject page }
            && page[TotalCountProperty] is JsonValue total
            && total.TryGetValue<int>(out var count)
                ? count
                : null;
    }

    private static CountSummary ToCountSummary(int? count) =>
        count is { } value
            ? new CountSummary { IsAvailable = true, Count = value }
            : new CountSummary { IsAvailable = false };

    private static bool IsDelayed(JsonObject workOrder) =>
        workOrder[IsDelayedProperty] is JsonValue value && value.TryGetValue<bool>(out var isDelayed) && isDelayed;

    private static bool TryReadText(JsonObject node, string property, out string text)
    {
        text = string.Empty;

        return node[property] is JsonValue value && value.TryGetValue(out text!);
    }
}
