using System.Management.Automation;
using System.Text.Json.Nodes;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Resolve environment values into a new cluster design for review.</para>
/// </summary>
/// <remarks>
/// Keep the source configuration unchanged. No node is contacted or configured.
/// </remarks>
/// <example>
/// <code>Resolve-XmipEnvironment -Path Design.xmip -Values Site.toml -OutFile Review.xmip</code>
/// <para>Apply typed variables to a new file without publishing it.</para>
/// </example>
[Cmdlet(VerbsDiagnostic.Resolve, "XmipEnvironment", SupportsShouldProcess = true)]
[OutputType(typeof(FileInfo))]
public sealed class ResolveXmipEnvironmentCommand : XmipIntegrationCommand
{
    /// <summary>Site TOML file containing the variables table.</summary>
    [Parameter(Mandatory = true, Position = 1)]
    [ValidateNotNullOrWhiteSpace]
    public string Values { get; set; } = string.Empty;

    /// <inheritdoc />
    protected override JsonObject Request()
    {
        return new JsonObject
        {
            ["action"] = "preprocess",
            ["values"] = ReadDocument(Values),
        };
    }
}
