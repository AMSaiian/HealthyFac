using HealthyFac.Testing.Containers;
using HealthyFac.Testing.Features;

namespace HealthyFac.Shared.UnitTests.Email.Smtp;

[Feature(TestFeatures.Companies)]
public sealed class MailpitCertificatesTests
{
    private const string MissingFileName = "missing.pem";
    private const string ScriptHint = "pwsh scripts/new-mailpit-cert.ps1";

    [Fact]
    public void Find_WhenFileIsMissing_ThrowsWithScriptHint()
    {
        var act = () => MailpitCertificates.Find(MissingFileName);

        act.Should().Throw<FileNotFoundException>().WithMessage($"*{ScriptHint}*");
    }
}
