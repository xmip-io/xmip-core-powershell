using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">The breakpoints of a cluster's debugger.</para>
/// </summary>
/// <remarks>
/// Each breakpoint set: its identifier, the Subscription's scope it stands
/// on, the Expression a Message's properties must hold, the hit it pauses
/// from, whether it pauses every Journey or one at a time, the one Journey it
/// is for, who set it and when, and how many Journeys reached it. Whether the
/// debugger is active is said with -Verbose. The Journeys paused at them are
/// Get-XmipScope -PausedJourney's.
/// </remarks>
/// <example>
/// <code>Get-XmipBreakpoint -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Every breakpoint of the node's cluster.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipBreakpoint")]
[OutputType(typeof(BreakpointRecord))]
public sealed class GetXmipBreakpointCommand : XmipDebuggerCommand
{
    /// <summary>
    /// <para type="description">One breakpoint, by its identifier. Omitted,
    /// every one.</para>
    /// </summary>
    [Parameter(Position = 0)]
    public string? Id { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        if (!TryRead(surface, out DebuggerState? state))
        {
            return;
        }

        WriteVerbose($"The debugger of {state.Cluster} is {state.State}");
        BreakpointRecord[] found =
        [
            .. state.Breakpoints.Where(one =>
                Id is null || string.Equals(one.Id, Id, StringComparison.OrdinalIgnoreCase)),
        ];

        foreach (BreakpointRecord one in found)
        {
            WriteObject(one);
        }

        if (Id is not null && found.Length == 0)
        {
            Refuse(new ErrorRecord(
                new ItemNotFoundException($"REFUSED: no breakpoint {Id} is set"),
                "XmipBreakpointNotFound",
                ErrorCategory.ObjectNotFound,
                Id));
        }
    }
}
