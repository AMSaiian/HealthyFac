using System.Net;
using System.Text.Json.Nodes;
using HealthyFac.Gateway.IntegrationTests.Composition.Data;
using HealthyFac.Gateway.IntegrationTests.Hosting;
using HealthyFac.Testing.Authentication;
using HealthyFac.Testing.Features;

namespace HealthyFac.Gateway.IntegrationTests.Composition;

[Collection(GatewayProxyCollection.Name)]
[Feature(TestFeatures.Gateway)]
public sealed class HomeSummaryCompositionTests(GatewayEnvironment environment) : IAsyncLifetime
{
    private readonly GatewayEnvironment _environment = environment;
    private readonly CompositionStubs _stubs = new();

    public async ValueTask InitializeAsync() => await _stubs.StartAsync();

    public async ValueTask DisposeAsync() => await _stubs.DisposeAsync();

    [Fact]
    public async Task Summary_WithAMissingDate_Returns400WithTheDateKeyAndCallsNoSource() =>
        await AssertRejectedAsync(HomeSummaryCompositionTestData.PublicPath);

    [Theory]
    [MemberData(
        nameof(HomeSummaryCompositionTestData.InvalidDates),
        MemberType = typeof(HomeSummaryCompositionTestData))]
    public async Task Summary_WithAnInvalidDate_Returns400WithTheDateKeyAndCallsNoSource(string date) =>
        await AssertRejectedAsync($"{HomeSummaryCompositionTestData.PublicPath}?date={Uri.EscapeDataString(date)}");

    [Fact]
    public async Task Summary_WithoutAToken_Returns401()
    {
        await using var gateway = _stubs.CreateGateway(_environment);
        using var client = gateway.CreateClient();

        using var response = await client.GetAsync(
            HomeSummaryCompositionTestData.PublicPathWithDate, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.Unauthorized);
    }

    [Fact]
    public async Task Summary_WithAValidDate_Returns200()
    {
        await using var gateway = _stubs.CreateGateway(_environment);
        using var client = gateway.CreateAuthenticatedClient();

        using var response = await client.GetAsync(
            HomeSummaryCompositionTestData.PublicPathWithDate, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.OK);
    }

    [Fact]
    public async Task Summary_WithAScheduleOfTwoBlocksAndThreeWorkOrders_ComposesTheMyDayPart()
    {
        _stubs.Core.Respond(
            HttpMethod.Get, CompositionStubs.CoreEmployeeSchedule, status: 200,
            HomeSummaryCompositionTestData.ScheduleJson);

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.ShiftsPermissions);
        var myDay = summary["myDay"]!;

        myDay["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        myDay["employeeId"]!.GetValue<string>().Should().Be(CompositionStubs.EmployeeId);
        myDay["workOrderCount"]!.GetValue<int>().Should().Be(expected: 3);
        myDay["delayedWorkOrderCount"]!.GetValue<int>().Should().Be(expected: 1);

        myDay["blocks"]!.AsArray()
            .Select(block => $"{block!["startLocal"]}|{block["endLocal"]}")
            .Should()
            .Equal("08:00:00|12:00:00", "13:00:00|17:00:00");

        _stubs.Core.Requests.Single(request => request.Path == CompositionStubs.CoreEmployeeSchedule)
            .Query.Should()
            .Be("?date=2026-11-29");
    }

    [Fact]
    public async Task Summary_WithoutShiftsRead_LeavesTheMyDayPartOutAndCallsNoEmployeeSource()
    {
        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.MachinesPermissions);

        summary["myDay"].Should().BeNull();
        _stubs.Core.Requests.Should().NotContain(request => request.Path == CompositionStubs.CoreCurrentEmployee);
    }

    [Fact]
    public async Task Summary_WhenThePersonHasNoEmployee_LeavesTheMyDayPartOutAndCallsNoSchedule()
    {
        _stubs.Core.Respond(HttpMethod.Get, CompositionStubs.CoreCurrentEmployee, status: 404, json: "{}");

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.ShiftsPermissions);

        summary["myDay"].Should().BeNull();
        _stubs.Core.Requests.Should().NotContain(request => request.Path.EndsWith("/schedule"));
    }

    [Theory]
    [MemberData(
        nameof(HomeSummaryCompositionTestData.MyDayFailures),
        MemberType = typeof(HomeSummaryCompositionTestData))]
    public async Task Summary_WhenAMyDayCallFails_MarksThePartUnavailable(string path, int status, string json)
    {
        _stubs.Core.Respond(HttpMethod.Get, path, status, json);

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.ShiftsPermissions);
        var myDay = summary["myDay"]!;

        myDay["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        myDay["workOrderCount"].Should().BeNull();
        myDay["blocks"].Should().BeNull();
    }

    [Fact]
    public async Task Summary_ForTheMyDayPart_SendsEachCoreRequestTheAuthorizationHeaderOfTheClient()
    {
        await using var gateway = _stubs.CreateGateway(_environment);

        using var client = gateway.CreateAuthenticatedClient(
            new TestTokenClaims { Permissions = HomeSummaryCompositionTestData.ShiftsPermissions });

        using var response = await client.GetAsync(
            HomeSummaryCompositionTestData.PublicPathWithDate, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.OK);

        _stubs.Core.Requests.Should().HaveCount(expected: 2);

        _stubs.Core.Requests.Select(request => request.Headers["Authorization"])
            .Should()
            .OnlyContain(value => value == client.DefaultRequestHeaders.Authorization!.ToString());
    }

    [Fact]
    public async Task Summary_ForTheCasesPart_SendsTheTwoFixedBodiesAndComposesTheCounts()
    {
        ServeCases(
            HomeSummaryCompositionTestData.PageWithTotal(total: 4),
            HomeSummaryCompositionTestData.PageWithTotal(total: 1));

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.CasesPermissions);
        var cases = summary["cases"]!;

        cases["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        cases["openCount"]!.GetValue<int>().Should().Be(expected: 4);
        cases["openAlarmCount"]!.GetValue<int>().Should().Be(expected: 1);

        var bodies = _stubs.Insights.Requests.Select(request => JsonNode.Parse(request.Body)!).ToList();

        bodies.Should().HaveCount(expected: 2);

        bodies.Should()
            .ContainSingle(body => JsonNode.DeepEquals(
                body, JsonNode.Parse(HomeSummaryCompositionTestData.OpenCasesBody)));

        bodies.Should()
            .ContainSingle(body => JsonNode.DeepEquals(
                body, JsonNode.Parse(HomeSummaryCompositionTestData.AlarmCasesBody)));
    }

    [Fact]
    public async Task Summary_WithoutCasesRead_LeavesTheCasesPartOutAndCallsNoInsights()
    {
        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.ShiftsPermissions);

        summary["cases"].Should().BeNull();
        _stubs.Insights.Requests.Should().BeEmpty();
    }

    [Fact]
    public async Task Summary_WhenTheAlarmCallFails_MarksTheCasesPartUnavailable()
    {
        ServeCases(
            HomeSummaryCompositionTestData.PageWithTotal(total: 4), alarmJson: "{}", alarmStatus: 500);

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.CasesPermissions);

        summary["cases"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        summary["cases"]!["openCount"].Should().BeNull();
    }

    [Fact]
    public async Task Summary_WhenInsightsIsStopped_MarksOnlyTheCasesPartUnavailable()
    {
        await _stubs.Insights.DisposeAsync();

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.CasesAndShiftsPermissions);

        summary["cases"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        summary["myDay"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
    }

    [Fact]
    public async Task Summary_WhenACasesBodyHasNoTotalCount_MarksTheCasesPartUnavailable()
    {
        ServeCases(
            HomeSummaryCompositionTestData.PageWithoutTotal,
            HomeSummaryCompositionTestData.PageWithTotal(total: 1));

        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.CasesPermissions);

        summary["cases"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
    }

    [Fact]
    public async Task Summary_ForTheDraftsPart_ComposesBothCounts()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);

        var drafts = (await GetSummaryAsync(HomeSummaryCompositionTestData.DraftPermissions))["drafts"]!;

        drafts["workOrderDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        drafts["workOrderDrafts"]!["count"]!.GetValue<int>().Should().Be(expected: 2);
        drafts["machinesWithDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        drafts["machinesWithDrafts"]!["count"]!.GetValue<int>().Should().Be(expected: 3);

        var draftSearch =
            _stubs.Core.Requests.Single(request => request.Path == CompositionStubs.CoreWorkOrderDraftSearch);

        JsonNode.DeepEquals(
                JsonNode.Parse(draftSearch.Body),
                JsonNode.Parse(HomeSummaryCompositionTestData.PendingWorkOrderDraftsBody))
            .Should()
            .BeTrue();
    }

    [Fact]
    public async Task Summary_ForTheDraftsPart_SendsOnlyTheMachinesWithACountAboveZero()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);

        _stubs.Telemetry.Respond(
            HttpMethod.Get,
            CompositionStubs.TelemetryPendingCounts,
            status: 200,
            HomeSummaryCompositionTestData.PendingCountsOfTwoMachines);

        await GetSummaryAsync(HomeSummaryCompositionTestData.DraftPermissions);

        var body = PendingDraftMachineSearches().Single();

        body["limit"]!.GetValue<int>().Should().Be(expected: 1);
        body["filter"]!["hasPendingDrafts"]!.GetValue<bool>().Should().BeTrue();

        body["filter"]!["pendingDefinitionDraftMachineIds"]!.AsArray()
            .Select(id => id!.GetValue<string>())
            .Should()
            .Equal("m1");
    }

    [Fact]
    public async Task Summary_WithoutDefinitionDraftsRead_LeavesTheMachinesWithDraftsPartOutAndCallsNoTelemetry()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);

        var drafts =
            (await GetSummaryAsync(HomeSummaryCompositionTestData.WithoutDefinitionDraftsPermissions))["drafts"]!;

        drafts["machinesWithDrafts"].Should().BeNull();
        drafts["workOrderDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        _stubs.Telemetry.Requests.Should().BeEmpty();
    }

    [Fact]
    public async Task Summary_WithoutAnyDraftPermission_LeavesTheDraftsPartOut()
    {
        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.WithoutDraftPermissions);

        summary["drafts"].Should().BeNull();
        _stubs.Core.Requests.Should().NotContain(request => request.Path == CompositionStubs.CoreWorkOrderDraftSearch);
        _stubs.Telemetry.Requests.Should().BeEmpty();
    }

    [Fact]
    public async Task Summary_WithoutWorkOrdersRead_LeavesTheWorkOrderDraftsPartOut()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);

        var drafts = (await GetSummaryAsync(HomeSummaryCompositionTestData.WithoutWorkOrdersPermissions))["drafts"]!;

        drafts["workOrderDrafts"].Should().BeNull();
        drafts["machinesWithDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        _stubs.Core.Requests.Should().NotContain(request => request.Path == CompositionStubs.CoreWorkOrderDraftSearch);
    }

    [Fact]
    public async Task
        Summary_WhenTelemetryIsUnavailable_MarksTheMachinesWithDraftsPartUnavailableAndSearchesNoMachines()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);
        _stubs.Telemetry.Respond(HttpMethod.Get, CompositionStubs.TelemetryPendingCounts, status: 503, json: "{}");

        var drafts = (await GetSummaryAsync(HomeSummaryCompositionTestData.DraftPermissions))["drafts"]!;

        drafts["machinesWithDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        drafts["machinesWithDrafts"]!["count"].Should().BeNull();
        PendingDraftMachineSearches().Should().BeEmpty();
    }

    [Fact]
    public async Task Summary_WhenTelemetryAnswersWithoutACountsList_MarksTheMachinesWithDraftsPartUnavailable()
    {
        ServeDrafts(draftTotal: 2, machineTotal: 3);
        _stubs.Telemetry.Respond(HttpMethod.Get, CompositionStubs.TelemetryPendingCounts, status: 200, json: "{}");

        var drafts = (await GetSummaryAsync(HomeSummaryCompositionTestData.DraftPermissions))["drafts"]!;

        drafts["machinesWithDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        drafts["machinesWithDrafts"]!["count"].Should().BeNull();
        PendingDraftMachineSearches().Should().BeEmpty();
    }

    [Fact]
    public async Task Summary_WhenTheDraftSearchFails_MarksTheWorkOrderDraftsPartUnavailable()
    {
        _stubs.Core.Respond(HttpMethod.Post, CompositionStubs.CoreWorkOrderDraftSearch, status: 500, json: "{}");

        var drafts = (await GetSummaryAsync(HomeSummaryCompositionTestData.DraftPermissions))["drafts"]!;

        drafts["workOrderDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        drafts["workOrderDrafts"]!["count"].Should().BeNull();
    }

    [Fact]
    public async Task Summary_ForTheMachinesPart_SendsTheThreeFixedBodiesAndComposesTheCounts()
    {
        ServeMachineStates(outOfServiceStatus: 200);

        var machines = (await GetSummaryAsync(HomeSummaryCompositionTestData.MachinesPermissions))["machines"]!;

        machines["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        machines["operationalCount"]!.GetValue<int>().Should().Be(expected: 5);
        machines["inMaintenanceCount"]!.GetValue<int>().Should().Be(expected: 1);
        machines["outOfServiceCount"]!.GetValue<int>().Should().Be(expected: 0);

        var bodies = _stubs.Core.Requests
            .Where(request => request.Path == CompositionStubs.CoreMachineSearch)
            .Select(request => JsonNode.Parse(request.Body)!)
            .ToList();

        bodies.Should().HaveCount(expected: 3);

        foreach (var state in HomeSummaryCompositionTestData.MachineStates)
        {
            var expected = JsonNode.Parse(HomeSummaryCompositionTestData.MachineStateBody(state));

            bodies.Should().ContainSingle(body => JsonNode.DeepEquals(body, expected));
        }
    }

    [Fact]
    public async Task Summary_WithoutMachinesRead_LeavesTheMachinesPartOutAndSearchesNoMachines()
    {
        var summary = await GetSummaryAsync(HomeSummaryCompositionTestData.ShiftsPermissions);

        summary["machines"].Should().BeNull();
        _stubs.Core.Requests.Should().NotContain(request => request.Path == CompositionStubs.CoreMachineSearch);
    }

    [Fact]
    public async Task Summary_WhenTheOutOfServiceCallFails_MarksTheMachinesPartUnavailable()
    {
        ServeMachineStates(outOfServiceStatus: 500);

        var machines = (await GetSummaryAsync(HomeSummaryCompositionTestData.MachinesPermissions))["machines"]!;

        machines["isAvailable"]!.GetValue<bool>().Should().BeFalse();
        machines["operationalCount"].Should().BeNull();
    }

    [Fact]
    public async Task Summary_WithAllPermissions_ComposesEveryPartAndForwardsOnlyTheAuthorizationHeader()
    {
        ServeMachineStates(outOfServiceStatus: 200);
        await using var gateway = _stubs.CreateGateway(_environment);

        using var client = gateway.CreateAuthenticatedClient(
            new TestTokenClaims { Permissions = HomeSummaryCompositionTestData.AllPermissions });

        client.DefaultRequestHeaders.Add(name: "X-Test-Echo", value: "1");

        using var response = await client.GetAsync(
            HomeSummaryCompositionTestData.PublicPathWithDate, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.OK);

        var summary = JsonNode.Parse(await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken))!;

        summary["myDay"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        summary["cases"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        summary["drafts"]!["workOrderDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        summary["drafts"]!["machinesWithDrafts"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();
        summary["machines"]!["isAvailable"]!.GetValue<bool>().Should().BeTrue();

        var sourceRequests = _stubs.Core.Requests.Concat(_stubs.Insights.Requests).Concat(_stubs.Telemetry.Requests);

        sourceRequests.Should().NotBeEmpty();
        sourceRequests.Should().OnlyContain(request => !request.Headers.ContainsKey("X-Test-Echo"));
    }

    private async Task<JsonNode> GetSummaryAsync(IReadOnlyList<string> permissions)
    {
        await using var gateway = _stubs.CreateGateway(_environment);
        using var client = gateway.CreateAuthenticatedClient(new TestTokenClaims { Permissions = permissions });

        using var response = await client.GetAsync(
            HomeSummaryCompositionTestData.PublicPathWithDate, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.OK);

        return JsonNode.Parse(await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken))!;
    }

    private void ServeCases(string openJson, string alarmJson, int alarmStatus = 200) =>
        _stubs.Insights.Respond(
            HttpMethod.Post,
            CompositionStubs.InsightsCaseSearch,
            requestBody => requestBody.Contains("severities") ? (alarmStatus, alarmJson) : (200, openJson));

    private void ServeDrafts(int draftTotal, int machineTotal)
    {
        _stubs.Core.Respond(
            HttpMethod.Post,
            CompositionStubs.CoreWorkOrderDraftSearch,
            status: 200,
            HomeSummaryCompositionTestData.PageWithTotal(draftTotal));

        _stubs.Core.Respond(
            HttpMethod.Post,
            CompositionStubs.CoreMachineSearch,
            requestBody => (
                200,
                HomeSummaryCompositionTestData.PageWithTotal(
                    requestBody.Contains("hasPendingDrafts") ? machineTotal : 0)));
    }

    private List<JsonNode> PendingDraftMachineSearches() =>
    [
        .. _stubs.Core.Requests
            .Where(request => request.Path == CompositionStubs.CoreMachineSearch
                && request.Body.Contains("hasPendingDrafts"))
            .Select(request => JsonNode.Parse(request.Body)!),
    ];

    private void ServeMachineStates(int outOfServiceStatus) =>
        _stubs.Core.Respond(
            HttpMethod.Post,
            CompositionStubs.CoreMachineSearch,
            requestBody => requestBody switch
            {
                _ when requestBody.Contains("operational") => (200, HomeSummaryCompositionTestData.PageWithTotal(5)),
                _ when requestBody.Contains("inMaintenance") => (200, HomeSummaryCompositionTestData.PageWithTotal(1)),
                _ when requestBody.Contains("outOfService") =>
                    (outOfServiceStatus, HomeSummaryCompositionTestData.PageWithTotal(0)),
                _ => (200, HomeSummaryCompositionTestData.PageWithTotal(0)),
            });

    private async Task AssertRejectedAsync(string path)
    {
        await using var gateway = _stubs.CreateGateway(_environment);
        using var client = gateway.CreateAuthenticatedClient();

        using var response = await client.GetAsync(path, TestContext.Current.CancellationToken);

        response.StatusCode.Should().Be(HttpStatusCode.BadRequest);

        var problem = JsonNode.Parse(await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken))!;

        problem["errors"]!["date"]!.AsArray()
            .Select(message => message!.GetValue<string>())
            .Should()
            .Equal("The date must be a calendar date in the form yyyy-MM-dd.");

        _stubs.Core.Requests.Should().BeEmpty();
        _stubs.Insights.Requests.Should().BeEmpty();
        _stubs.Telemetry.Requests.Should().BeEmpty();
    }
}
