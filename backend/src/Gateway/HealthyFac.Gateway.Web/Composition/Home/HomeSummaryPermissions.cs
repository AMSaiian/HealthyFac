namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// The permissions that decide which parts of the home summary the Gateway composes. The Gateway reads them from the
/// token, and the services still check their own permissions.
/// </summary>
public static class HomeSummaryPermissions
{
    public static class Records
    {
        public const string ShiftsRead = "shifts:read";
        public const string CasesRead = "cases:read";
        public const string MachinesRead = "machines:read";
        public const string WorkOrdersRead = "work-orders:read";
    }

    public static class Drafts
    {
        public const string WorkOrderDraftsRead = "drafts:read";
        public const string DefinitionDraftsRead = "definition-drafts:read";
    }
}
