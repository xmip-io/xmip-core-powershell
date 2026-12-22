using System.Management.Automation;
using System.Text.Json.Nodes;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Stage an Integration in a new target configuration.</para>
/// </summary>
/// <remarks>
/// Compare dependencies and stage a new configuration with the target site bindings.
/// Conflicts block import. The target stays unchanged.
/// </remarks>
/// <example>
/// <code>Import-XmipIntegration -Path QA.xmip -Package Orders.toml -OutFile Review.xmip</code>
/// <para>Create a new file for review without changing the environment.</para>
/// </example>
[Cmdlet(VerbsData.Import, "XmipIntegration", SupportsShouldProcess = true)]
[OutputType(typeof(FileInfo))]
public sealed class ImportXmipIntegrationCommand : XmipIntegrationCommand
{
    /// <summary>Integration package TOML path.</summary>
    [Parameter(Mandatory = true, Position = 1)]
    [ValidateNotNullOrWhiteSpace]
    public string Package { get; set; } = string.Empty;

    /// <summary>Binding profile for the target site.</summary>
    [Parameter]
    public string? Bindings { get; set; }

    /// <summary>Site TOML file containing typed binding variables.</summary>
    [Parameter]
    public string? Values { get; set; }

    /// <inheritdoc />
    protected override JsonObject Request()
    {
        return new JsonObject
        {
            ["action"] = "import",
            ["package"] = ReadDocument(Package),
            ["bindings"] = Bindings is null ? null : ReadDocument(Bindings),
            ["values"] = Values is null ? null : ReadDocument(Values),
        };
    }
}
