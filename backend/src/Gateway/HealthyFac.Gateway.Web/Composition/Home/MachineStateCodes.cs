namespace HealthyFac.Gateway.Web.Composition.Home;

/// <summary>
/// The machine state codes that the machine search of Core accepts. The Gateway references no service layer, so it
/// repeats the codes that the public API defines.
/// </summary>
public static class MachineStateCodes
{
    public const string Operational = "operational";
    public const string InMaintenance = "inMaintenance";
    public const string OutOfService = "outOfService";
}
