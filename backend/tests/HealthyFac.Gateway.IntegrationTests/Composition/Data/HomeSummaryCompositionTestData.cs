using HealthyFac.Testing.Authentication;

namespace HealthyFac.Gateway.IntegrationTests.Composition.Data;

public static class HomeSummaryCompositionTestData
{
    public const string Date = "2026-11-29";
    public const string PublicPath = "/api/home/v1/summary";

    public static readonly IReadOnlyList<string> AllPermissions =
    [
        .. TestTokenFactory.SupervisorPermissions,
        "cases:read",
        "drafts:read",
        "definition-drafts:read",
    ];

    public const string ScheduleJson = """
                                       {"date":"2026-11-29","timeZoneId":"Europe/Kyiv","source":"template",
                                        "blocks":[
                                         {"startLocal":"08:00:00","endLocal":"12:00:00"},
                                         {"startLocal":"13:00:00","endLocal":"17:00:00"}],
                                        "workOrders":[{"id":"w1","isDelayed":false},{"id":"w2","isDelayed":true},
                                                      {"id":"w3","isDelayed":false}]}
                                       """;

    public const string OpenCasesBody = """{"offset":0,"limit":1,"filter":{"states":{"values":["open"]}}}""";

    public const string AlarmCasesBody = """
                                         {"offset":0,"limit":1,"filter":{"states":{"values":["open"]},
                                          "severities":{"values":["alarm"]}}}
                                         """;

    public static readonly string[] MachineStates = ["operational", "inMaintenance", "outOfService"];

    public const string PageWithoutTotal = """{"items":[]}""";

    public const string PendingWorkOrderDraftsBody =
        """{"offset":0,"limit":1,"filter":{"states":{"values":["pending"]}}}""";

    public const string PendingCountsOfTwoMachines =
        """{"counts":[{"machineId":"m1","count":2},{"machineId":"m2","count":0}]}""";

    public const string ScheduleWithABlockWithoutAnEnd = """
                                                         {"blocks":[{"startLocal":"08:00:00"}],
                                                          "workOrders":[]}
                                                         """;

    public static readonly string[] ShiftsPermissions = ["shifts:read"];

    public static readonly string[] CasesPermissions = ["cases:read"];

    public static readonly string[] MachinesPermissions = ["machines:read"];

    public static readonly string[] CasesAndShiftsPermissions = ["cases:read", "shifts:read"];

    public static readonly string[] DraftPermissions =
        ["drafts:read", "work-orders:read", "machines:read", "definition-drafts:read"];

    public static readonly string[] WithoutDefinitionDraftsPermissions =
        ["drafts:read", "work-orders:read", "machines:read"];

    public static readonly string[] WithoutDraftPermissions = ["work-orders:read", "machines:read"];

    public static readonly string[] WithoutWorkOrdersPermissions =
        ["drafts:read", "machines:read", "definition-drafts:read"];

    public static string PublicPathWithDate => $"{PublicPath}?date={Date}";

    /// <summary>Dates that the summary rejects: empty, impossible, and in a wrong form.</summary>
    public static TheoryData<string> InvalidDates => [string.Empty, "2026-13-01", "29.11.2026", "abc"];

    /// <summary>The failures of the <c>myDay</c> calls that make the part unavailable: a status and a path.</summary>
    public static TheoryData<string, int, string> MyDayFailures =>
        new()
        {
            { CompositionStubs.CoreCurrentEmployee, 500, "{}" },
            { CompositionStubs.CoreEmployeeSchedule, 500, "{}" },
            { CompositionStubs.CoreEmployeeSchedule, 403, "{}" },
            { CompositionStubs.CoreEmployeeSchedule, 200, """{"blocks":[]}""" },
            { CompositionStubs.CoreEmployeeSchedule, 200, ScheduleWithABlockWithoutAnEnd },
        };

    /// <summary>The body of the machine search for one state.</summary>
    public static string MachineStateBody(string state) =>
        """{"offset":0,"limit":1,"filter":{"states":{"values":[""" + $"\"{state}\"" + """]}}}""";

    /// <summary>A search answer with no rows and a total count.</summary>
    public static string PageWithTotal(int total) => $$"""{"items":[],"totalCount":{{total}}}""";
}
