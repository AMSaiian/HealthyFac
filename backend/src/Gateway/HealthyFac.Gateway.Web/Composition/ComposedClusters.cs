namespace HealthyFac.Gateway.Web.Composition;

/// <summary>
/// The IDs of the YARP clusters that the Gateway calls itself to compose a response.
/// </summary>
public static class ComposedClusters
{
    public const string Core = "core";
    public const string Telemetry = "telemetry";
    public const string Insights = "insights";
}
