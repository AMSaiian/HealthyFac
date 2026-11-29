using HealthyFac.Gateway.IntegrationTests.Hosting;

namespace HealthyFac.Gateway.IntegrationTests.Composition.Data;

/// <summary>
/// Holds the stand-ins for Core and Telemetry of a composition test and the gateway that calls them. The defaults
/// answer every internal path that the composed endpoints call, so a test changes only what it checks.
/// </summary>
public sealed class CompositionStubs : IAsyncDisposable
{
    public const string AttemptId = "v1.attempt";
    public const string MachineId = "v1.machine";
    public const string ChatId = "v1.chat";
    public const string PublicBase = "/api/core/v1";
    public const string OkJson = "{}";

    public static string PublicMachineDismiss => $"{PublicBase}/machines/{MachineId}/drafts/dismiss";

    public static string PublicAttemptDismiss => $"{PublicBase}/ingest-attempts/{AttemptId}/drafts/dismiss";

    public static string PublicAttemptDrafts => $"{PublicBase}/ingest-attempts/{AttemptId}/drafts";

    public static string PublicChatDismiss => $"{PublicBase}/chats/{ChatId}/drafts/dismiss";

    public static string PublicChatDrafts => $"{PublicBase}/chats/{ChatId}/drafts";

    public static string PublicChatDraftSearch => $"{PublicBase}/chats/{ChatId}/drafts/search";

    public static string PublicMachineDraftSearch => $"{PublicBase}/machines/{MachineId}/drafts/search";

    public static string PublicAttemptDraftSearch => $"{PublicBase}/ingest-attempts/{AttemptId}/drafts/search";

    public static string PublicMachineSearch => $"{PublicBase}/machines/search";

    public StubApiServer Core { get; } = new();

    public StubApiServer Telemetry { get; } = new();

    public StubApiServer Insights { get; } = new();

    public static string CoreAttemptDrafts => $"/v1/ingest-attempts/{AttemptId}/drafts";

    public static string TelemetryAttemptDrafts => $"/v1/ingest-attempts/{AttemptId}/definition-drafts";

    public static string CoreMachineDismiss => $"/v1/machines/{MachineId}/drafts/dismiss";

    public static string TelemetryMachineDismiss => $"/v1/machines/{MachineId}/definition-drafts/dismiss";

    public static string CoreAttemptDismiss => $"/v1/ingest-attempts/{AttemptId}/drafts/dismiss";

    public static string TelemetryAttemptDismiss => $"/v1/ingest-attempts/{AttemptId}/definition-drafts/dismiss";

    public static string CoreChatDrafts => $"/v1/chats/{ChatId}/drafts";

    public static string TelemetryChatDrafts => $"/v1/chats/{ChatId}/definition-drafts";

    public static string CoreChatDismiss => $"/v1/chats/{ChatId}/drafts/dismiss";

    public static string TelemetryChatDismiss => $"/v1/chats/{ChatId}/definition-drafts/dismiss";

    public static string CoreChatSearch => $"/v1/chats/{ChatId}/drafts/search";

    public static string TelemetryChatSearch => $"/v1/chats/{ChatId}/definition-drafts/search";

    public const string EmployeeId = "v1.employee";
    public const string CoreCurrentEmployee = "/v1/employees/me";
    public const string CoreEmployeeSchedule = "/v1/employees/" + EmployeeId + "/schedule";
    public const string InsightsCaseSearch = "/v1/cases/search";
    public const string CoreWorkOrderDraftSearch = "/v1/work-order-drafts/search";
    public const string CoreMachineSearch = "/v1/machines/search";
    public const string TelemetryPendingCounts = "/v1/definition-drafts/pending-counts";

    public async Task StartAsync()
    {
        await Core.StartAsync();
        await Telemetry.StartAsync();
        await Insights.StartAsync();
        ServeDefaults();
    }

    public GatewayFactory CreateGateway(
        GatewayEnvironment environment,
        IReadOnlyDictionary<string, string>? extraSettings = null
    ) =>
        environment.CreateGateway(
            Core.Address,
            settings: new Dictionary<string, string>(extraSettings ?? new Dictionary<string, string>())
            {
                [GatewaySettingKeys.TelemetryAddress] = Telemetry.Address,
                [GatewaySettingKeys.TelemetryHealthAddress] = Telemetry.Address,
                [GatewaySettingKeys.InsightsAddress] = Insights.Address,
                [GatewaySettingKeys.InsightsHealthAddress] = Insights.Address,
            });

    public async ValueTask DisposeAsync()
    {
        await Core.DisposeAsync();
        await Telemetry.DisposeAsync();
        await Insights.DisposeAsync();
    }

    private void ServeDefaults()
    {
        DraftSourceStub.Serve(Core, DraftSearchCompositionTestData.CoreSearchPath, []);
        DraftSourceStub.Serve(Telemetry, DraftSearchCompositionTestData.TelemetrySearchPath, []);

        Core.Respond(
            HttpMethod.Post,
            DraftSearchCompositionTestData.NamesPath,
            status: 200,
            json: "{\"machines\":[],\"machineDrafts\":[]}");

        Core.Respond(HttpMethod.Get, CoreAttemptDrafts, status: 200, json: "{\"groups\":[]}");

        Telemetry.Respond(
            HttpMethod.Get, TelemetryAttemptDrafts, status: 200, json: "{\"metrics\":[],\"statuses\":[]}");

        Core.Respond(HttpMethod.Get, CoreChatDrafts, status: 200, json: "{\"groups\":[]}");

        Telemetry.Respond(
            HttpMethod.Get, TelemetryChatDrafts, status: 200, json: "{\"metrics\":[],\"statuses\":[]}");

        Core.Respond(HttpMethod.Post, CoreChatDismiss, status: 200, json: "{\"dismissedCount\":0}");
        Telemetry.Respond(HttpMethod.Post, TelemetryChatDismiss, status: 200, json: "{\"dismissedCount\":0}");
        DraftSourceStub.Serve(Core, CoreChatSearch, []);
        DraftSourceStub.Serve(Telemetry, TelemetryChatSearch, []);
        Core.Respond(HttpMethod.Post, CoreMachineDismiss, status: 200, json: "{\"dismissedCount\":0}");
        Telemetry.Respond(HttpMethod.Post, TelemetryMachineDismiss, status: 200, json: "{\"dismissedCount\":0}");
        Core.Respond(HttpMethod.Post, CoreAttemptDismiss, status: 200, json: "{\"dismissedCount\":0}");
        Telemetry.Respond(HttpMethod.Post, TelemetryAttemptDismiss, status: 200, json: "{\"dismissedCount\":0}");
        Core.Respond(HttpMethod.Post, CoreMachineSearch, status: 200, json: "{\"items\":[],\"totalCount\":0}");
        Telemetry.Respond(HttpMethod.Get, TelemetryPendingCounts, status: 200, json: "{\"counts\":[]}");

        Core.Respond(
            HttpMethod.Get,
            CoreCurrentEmployee,
            status: 200,
            "{\"id\":\"v1.employee\",\"firstName\":\"Ada\","
            + "\"lastName\":\"Lovelace\",\"roleCode\":\"supervisor\"}");

        Core.Respond(
            HttpMethod.Get,
            CoreEmployeeSchedule,
            status: 200,
            "{\"date\":\"2026-11-29\",\"timeZoneId\":\"Europe/Kyiv\",\"source\":\"template\","
            + "\"blocks\":[],\"workOrders\":[]}");

        Insights.Respond(HttpMethod.Post, InsightsCaseSearch, status: 200, json: "{\"items\":[],\"totalCount\":0}");

        Core.Respond(
            HttpMethod.Post, CoreWorkOrderDraftSearch, status: 200, json: "{\"items\":[],\"totalCount\":0}");
    }
}
