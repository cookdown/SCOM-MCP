namespace CookdownCommunity.Scom.Mcp.Core.Configuration;

/// <summary>
/// Bound from the <c>Scom</c> section: <c>appsettings.json</c> beside the exe, the environment
/// variable <c>SCOM_SERVER</c> or <c>SCOM_Scom__ManagementServer</c>, or the command-line argument
/// <c>--Scom:ManagementServer=&lt;name&gt;</c>.
/// </summary>
/// <remarks>
/// Credentials are deliberately not bound here. At connect time the server uses
/// <c>SCOM_USERNAME</c> and <c>SCOM_PASSWORD</c> when set (the test path), otherwise the
/// Windows Credential Manager entry named by <c>SCOM_CREDENTIAL_TARGET</c> (default
/// <c>cookdown-scom-mcp</c>), otherwise its own Windows account.
/// </remarks>
public sealed class ScomConnectionOptions
{
    public const string SectionName = "Scom";

    /// <summary>
    /// The management server to connect to. No default: an unset value is reported to the
    /// caller rather than silently falling back to <c>localhost</c>.
    /// </summary>
    public string? ManagementServer { get; set; }
}
