using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Pause everything at and beneath a scope.</para>
/// </summary>
/// <remarks>
/// A paused scope takes no new work until it is resumed: a Receive Location
/// takes nothing in, a Send Port sends nothing and a Work Process takes no
/// turn, each holding what arrives; its health says Paused, and by whom. The
/// node the scope is on takes the act at its door, as it takes a
/// Subscription's pause, and audits it (ADR-0014, amendment 2026-12-09).
/// Each scope's <see cref="ScopeOperation"/> says what came of it: Taken;
/// Asked, with a warning, where its node has not taken it yet; or Refused,
/// an error in the node's words. A snapshot is never acted on, and a scope
/// above the nodes is refused: pause each node, or a scope beneath one.
/// </remarks>
/// <example>
/// <code>Suspend-XmipScope -Who alice -Local xmip-&lt;cluster&gt;-&lt;node&gt; -Scope (
///     'xmip:///&lt;cluster&gt;/node/&lt;node&gt;/ReceivePort')</code>
/// <para>Pauses everything the node receives, its receive stage named where it
/// begins, asked of the node on this machine at that local endpoint, alice
/// recorded as who paused it.</para>
/// </example>
[Cmdlet(VerbsLifecycle.Suspend, "XmipScope", SupportsShouldProcess = true)]
[OutputType(typeof(ScopeOperation))]
public sealed class SuspendXmipScopeCommand : XmipScopeCommand
{
    /// <summary>
    /// <para type="description">Who is pausing; the runtime records it as the
    /// evidence of the Paused mood. The current user when omitted.</para>
    /// </summary>
    [Parameter]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override ScopeAction Action => ScopeAction.Pause;

    /// <inheritdoc />
    protected override string Actor => ScopeOperation.Who(Who);
}
