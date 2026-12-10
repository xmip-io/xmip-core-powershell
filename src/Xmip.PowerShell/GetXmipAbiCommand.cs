using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

// The three operator answers that describe the binding, as cmdlets: this one,
// ConvertFrom-XmipStatus and Get-XmipModuleDescriptor, each in its file. Each is
// the same answer `xmip` gives on the command line — abi, status, probe — and
// must stay so: two surfaces disagreeing over one boundary is the BizTalk
// console-versus-provider drift ADR-0014 exists to prevent. Since 2026-09-09
// that is held by construction rather than by care: both call Xmip.Abi in
// xmip-core-abi, the one binding over the header; since 2026-11-17 both take
// the answer itself from the runtime — AbiBoundaries and StatusMeaning,
// section 28.3 — and the probe from the runtime's one loader, through the C
// ABI (xmip_module_probe_v1), and render or emit it.
//
// Objects out, never text. The cli renders for a human; a cmdlet's caller
// pipes, filters and compares, and a rendered string can do none of that.

/// <summary>
/// <para type="synopsis">The two boundaries this build speaks.</para>
/// </summary>
/// <remarks>
/// Both boundaries, versioned apart (ADR-0027 clause 2): the module boundary
/// a Module plugs into and the operator boundary a surface drives from — the
/// same <see cref="AbiBoundaries"/> <c>xmip abi</c> prints.
/// </remarks>
/// <example>
/// <code>Get-XmipAbi</code>
/// <para>The module boundary and the operator boundary this build speaks,
/// each with its version.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipAbi")]
[OutputType(typeof(AbiBoundaries))]
public sealed class GetXmipAbiCommand : XmipCommand
{
    /// <inheritdoc />
    protected override void Process()
    {
        WriteObject(RuntimeLibrary.Rules.Sentences.Boundaries());
    }
}
