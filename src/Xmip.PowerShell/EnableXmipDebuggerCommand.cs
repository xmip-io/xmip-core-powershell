using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Activate the debugger of a cluster: Journeys pause at
/// its breakpoints.</para>
/// </summary>
/// <remarks>
/// The debugger is off until it is activated, and off again once every node of
/// the cluster stopped. While it is active a Journey that reaches a breakpoint
/// pauses before its Subscription's destination takes it, its place kept,
/// those behind it in its sequence waiting and every other passing. An
/// Operator's act, audited with who took it.
/// </remarks>
/// <example>
/// <code>Enable-XmipDebugger -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Journeys pause at the breakpoints of the node's cluster from now on.</para>
/// </example>
[Cmdlet(VerbsLifecycle.Enable, "XmipDebugger", SupportsShouldProcess = true)]
[OutputType(typeof(ObjectActed))]
public sealed class EnableXmipDebuggerCommand : XmipDebuggerCommand
{
    /// <summary>
    /// <para type="description">Who acts, as the node's audit records it. The
    /// current user when omitted.</para>
    /// </summary>
    [Parameter]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        if (TryRead(surface, out Operate.DebuggerState? state))
        {
            Take(surface, "Activate", state, Who);
        }
    }
}
