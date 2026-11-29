using HealthyFac.Testing.Repository;

namespace HealthyFac.Testing.Containers;

/// <summary>
/// Finds the Mailpit certificate files of the <c>docker/certs</c> folder for the tests. The script
/// <c>scripts/new-mailpit-cert.ps1</c> creates the files with mkcert, and Git ignores them.
/// </summary>
public static class MailpitCertificates
{
    public const string CertificateFileName = "mailpit.pem";

    public const string KeyFileName = "mailpit-key.pem";

    public const string RootCaFileName = "mkcert-root-ca.pem";

    private static readonly string[] CertificateDirectory = ["docker", "certs"];

    /// <summary>
    /// Finds a file in <c>docker/certs</c> under the repository root.
    /// </summary>
    /// <param name="fileName">The file name, for example <see cref="CertificateFileName"/>.</param>
    /// <returns>The full path of the file.</returns>
    /// <exception cref="FileNotFoundException">
    /// Thrown when the repository root holds no such file. The message names the script that creates it.
    /// </exception>
    public static string Find(string fileName)
    {
        var candidate = Path.Combine([RepositoryRoot.Find().FullName, .. CertificateDirectory, fileName]);

        return File.Exists(candidate)
            ? candidate
            : throw new FileNotFoundException(
                $"The file {fileName} was not found in docker/certs. "
                + "Run pwsh scripts/new-mailpit-cert.ps1 once (docker/certs/README.md).");
    }
}
