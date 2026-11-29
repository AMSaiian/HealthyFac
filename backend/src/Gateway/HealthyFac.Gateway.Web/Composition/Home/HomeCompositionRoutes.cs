using HealthyFac.Gateway.Web.Composition.Drafts;

namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// Defines the public route of the composed home summary and the internal paths of its calls.
/// </summary>
public static class HomeCompositionRoutes
{
    public const string DateParameter = "date";
    public const string DateFormat = "yyyy-MM-dd";

    public const string Summary = "/api/home/" + DraftCompositionRoutes.VersionSegment + "/summary";

    /// <summary>The Core path of the employee of the person.</summary>
    public static string CoreCurrentEmployee(string version) => $"/{version}/employees/me";

    /// <summary>The Core path of the schedule of an employee on a date.</summary>
    public static string CoreEmployeeSchedule(string version, string employeeId, string date) =>
        $"/{version}/employees/{Uri.EscapeDataString(employeeId)}/schedule?date={date}";

    /// <summary>The Insights path of the case search.</summary>
    public static string InsightsCaseSearch(string version) => $"/{version}/cases/search";

    /// <summary>The Core path of the work order draft search.</summary>
    public static string CoreWorkOrderDraftSearch(string version) => $"/{version}/work-order-drafts/search";
}
