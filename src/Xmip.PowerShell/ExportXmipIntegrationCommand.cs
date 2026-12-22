using System.Management.Automation;
using System.Text.Json.Nodes;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Export an Integration and its design dependencies.</para>
/// </summary>
/// <remarks>
/// Write a portable TOML package to a new file. Site bindings and Party identities
/// stay with the source environment.
/// </remarks>
/// <example>
/// <code>Export-XmipIntegration -Path Dev.xmip -Name Orders -OutFile Orders.toml</code>
/// <para>Create a new file for review without changing the environment.</para>
/// </example>
[Cmdlet(VerbsData.Export, "XmipIntegration", SupportsShouldProcess = true)]
[OutputType(typeof(FileInfo))]
public sealed class ExportXmipIntegrationCommand : XmipIntegrationCommand
{
    /// <summary>Integration name in the source configuration.</summary>
    [Parameter(Mandatory = true, Position = 1)]
    [ValidateNotNullOrWhiteSpace]
    public string Name { get; set; } = string.Empty;

    /// <inheritdoc />
    protected override JsonObject Request()
    {
        return new JsonObject
        {
            ["action"] = "export",
            ["name"] = Name,
        };
    }
}
