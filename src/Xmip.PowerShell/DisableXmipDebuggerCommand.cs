using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Deactivate the debugger of a cluster: every paused Journey goes on.</para>
/// </summary>
/// <remarks>
/// Every Journey paused at a breakpoint goes on from there and none pauses any
/// more; the breakpoints stay set for the next time the debugger is
/// activated. An Operator's act, audited with who took it.
/// </remarks>
/// <example>
/// <code>Disable-XmipDebugger -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Every paused Journey of the node's cluster goes on, and none pauses.</para>
/// </example>
[Cmdlet(VerbsLifecycle.Disable, "XmipDebugger", SupportsShouldProcess = true)]
[OutputType(typeof(ObjectActed))]
public sealed class DisableXmipDebuggerCommand : XmipDebuggerCommand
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
            Take(surface, "Deactivate", state, Who);
        }
    }
}
