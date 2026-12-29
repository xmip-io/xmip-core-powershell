using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Remove a breakpoint.</para>
/// </summary>
/// <remarks>
/// No Journey pauses at it any more; one paused there stays so until it is
/// resumed (Invoke-XmipAction -Action Resume) or the debugger is deactivated
/// (Disable-XmipDebugger). An Operator's act, audited with who took it.
/// </remarks>
/// <example>
/// <code>$local = @{ Local = 'xmip-&lt;cluster&gt;-&lt;node&gt;' }
/// Get-XmipBreakpoint @local | Remove-XmipBreakpoint @local</code>
/// <para>Removes every breakpoint of the node's cluster.</para>
/// </example>
[Cmdlet(VerbsCommon.Remove, "XmipBreakpoint", SupportsShouldProcess = true)]
[OutputType(typeof(ObjectActed))]
public sealed class RemoveXmipBreakpointCommand : XmipDebuggerCommand
{
    /// <summary>
    /// <para type="description">The breakpoint's identifier, as
    /// Get-XmipBreakpoint emits it.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipelineByPropertyName = true)]
    public string Id { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">Who acts, as the node's audit records it. The
    /// current user when omitted.</para>
    /// </summary>
    [Parameter]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        if (!TryRead(surface, out DebuggerState? state))
        {
            return;
        }

        BreakpointRecord? one = state.Breakpoints.FirstOrDefault(one =>
            string.Equals(one.Id, Id, StringComparison.OrdinalIgnoreCase));

        if (one is null)
        {
            Refuse(new ErrorRecord(
                new ItemNotFoundException($"REFUSED: no breakpoint {Id} is set"),
                "XmipBreakpointNotFound",
                ErrorCategory.ObjectNotFound,
                Id));
            return;
        }

        Take(surface, "Remove", one, Who);
    }
}
