using System.Management.Automation;
using Xmip.Abi.Module;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

// One of the three answers that describe the binding; GetXmipAbiCommand.cs
// says why they are cmdlets.

/// <summary>
/// <para type="synopsis">What a status code from the boundary means.</para>
/// </summary>
/// <remarks>
/// ConvertFrom, because that is what it does: a number crosses the boundary
/// and becomes something an operator can act on. The grouping is the useful
/// part — a caller error will fail again unchanged, and only some codes are
/// worth a retry.
/// </remarks>
/// <example>
/// <code>ConvertFrom-XmipStatus -Code 3</code>
/// <para>What status code 3 means, and whether a retry can help.</para>
/// </example>
[Cmdlet(VerbsData.ConvertFrom, "XmipStatus")]
[OutputType(typeof(StatusMeaning))]
public sealed class ConvertFromXmipStatusCommand : XmipCommand
{
    /// <summary>
    /// <para type="description">The code as the boundary returned it.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
    public int[] Code { get; set; } = [];

    /// <inheritdoc />
    protected override void Process()
    {
        foreach (int code in Code)
        {
            WriteObject(RuntimeLibrary.Rules.Sentences.Meaning((XmipStatus)code));
        }
    }
}
