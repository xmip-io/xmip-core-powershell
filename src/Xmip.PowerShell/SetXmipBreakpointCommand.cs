using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Set a breakpoint on a Subscription, or change
/// one.</para>
/// </summary>
/// <remarks>
/// A Journey that reaches it, while the debugger is active, pauses before the
/// Subscription's destination takes it. It is set on every node of the
/// cluster or on one, by its scope, and pauses one Journey at a time, the
/// next once that one is resumed, unless -All is given. A breakpoint may be
/// set before the debugger is activated, and pauses nothing until then. An
/// Operator's act, audited with who took it.
/// </remarks>
/// <example>
/// <code>Set-XmipBreakpoint -Scope xmip:///&lt;cluster&gt;/subscription/edi -Local (
///     'xmip-&lt;cluster&gt;-&lt;node&gt;')</code>
/// <para>The next Journey of the Subscription edi pauses, on whichever node
/// it runs.</para>
/// </example>
[Cmdlet(VerbsCommon.Set, "XmipBreakpoint", SupportsShouldProcess = true)]
[OutputType(typeof(BreakpointRecord))]
public sealed class SetXmipBreakpointCommand : XmipDebuggerCommand
{
    /// <summary>
    /// <para type="description">The Subscription's scope:
    /// xmip:///&lt;cluster&gt;/subscription/&lt;name&gt; on every node, or
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;/subscription/&lt;name&gt; on
    /// one.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipelineByPropertyName = true)]
    public string Scope { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">Pause only a Message whose properties this
    /// Expression holds for. Omitted, any.</para>
    /// </summary>
    [Parameter]
    public string? Expression { get; set; }

    /// <summary>
    /// <para type="description">Pause from this hit on, counted from 1, the
    /// first when omitted.</para>
    /// </summary>
    [Parameter]
    public ulong FromHit { get; set; }

    /// <summary>
    /// <para type="description">Pause every Journey that reaches it, not one
    /// at a time.</para>
    /// </summary>
    [Parameter]
    public SwitchParameter All { get; set; }

    /// <summary>
    /// <para type="description">Pause this Journey alone, by its
    /// identifier.</para>
    /// </summary>
    [Parameter]
    public string? Journey { get; set; }

    /// <summary>
    /// <para type="description">The breakpoint to replace, by its identifier.
    /// Omitted, a new one.</para>
    /// </summary>
    [Parameter]
    public string? Id { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        if (!ShouldProcess(Scope, "Set a breakpoint"))
        {
            return;
        }

        Acting(Scope);
        BreakpointAsked asked = new(Scope, Expression, FromHit, All, Journey, Id);

        if (!surface.TrySetBreakpoint(
            asked, caller: null, out string? id, out string said, out bool uncertain))
        {
            if (uncertain)
            {
                Doubt(Scope, said, asked);
                return;
            }

            Refuse(new ErrorRecord(
                new InvalidOperationException(said),
                "XmipBreakpointRefused",
                ErrorCategory.InvalidOperation,
                Scope));
            return;
        }

        Acted(Scope, said);

        if (TryRead(surface, out DebuggerState? state))
        {
            foreach (BreakpointRecord one in state.Breakpoints.Where(one => one.Id == id))
            {
                WriteObject(one);
            }
        }
    }
}
