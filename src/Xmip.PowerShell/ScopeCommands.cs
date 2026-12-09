using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

// The two acts the operator boundary carries (ADR-0027 clause 5), as cmdlets.
// Suspend rather than Pause because Pause is not an approved verb. Each emits
// the ScopeOperation the surface returns and `xmip pause` renders, so a
// pipeline object and an exit code say the same thing, decided in one place
// (IOperatorSurface.Control). There is no Start, Stop or Restart: the
// boundary has no such call, and the thing that watches must not be able to
// stop the thing it watches.

/// <summary>What the two scope cmdlets share: the surface, the scopes, the act —
/// each scope's act audited as it begins and as it ends (ADR-0062).</summary>
public abstract class XmipScopeCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">The Xmip URI to act on, such as
    /// xmip:///&lt;cluster&gt;, or a wildcard over the scopes that exist. Everything
    /// beneath each is included; a wildcard names several subtrees and opens
    /// no wider one.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
    [SupportsWildcards]
    public string[] Scope { get; set; } = [];

    /// <summary>The act, and how ShouldProcess names it.</summary>
    protected abstract ScopeAction Action { get; }

    /// <summary>Who is acting, as the runtime records it.</summary>
    protected virtual string Actor => ScopeOperation.Who(null);

    /// <inheritdoc />
    protected override void Process()
    {
        foreach (string argument in Scope)
        {
            if (Select(argument) is not { } chosen)
            {
                continue;
            }

            foreach (string scope in chosen.Scopes)
            {
                if (!ShouldProcess(scope, Action.ToString()))
                {
                    continue;
                }

                Acting(scope);
                ScopeOperation operation = Surface.Control(scope, Action, Actor, caller: null);

                if (operation.Outcome == ActOutcome.Refused)
                {
                    Refuse(new ErrorRecord(
                        new InvalidOperationException(operation.Result),
                        "XmipScopeOperationRefused",
                        ErrorCategory.InvalidOperation,
                        scope));

                    continue;
                }

                if (operation.Outcome == ActOutcome.Asked)
                {
                    WriteWarning(operation.Result);
                }

                Acted(scope, operation.Result);
                WriteObject(operation);
            }
        }
    }
}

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
/// <code>Suspend-XmipScope -Scope xmip:///&lt;cluster&gt;/node/&lt;node&gt;/ReceivePort -Who alice `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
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

/// <summary>
/// <para type="synopsis">Resume everything at and beneath a scope.</para>
/// </summary>
/// <remarks>
/// What the scope held while it was paused is taken up again, oldest first.
/// The node the scope is on takes the act at its door and audits it
/// (ADR-0014, amendment 2026-12-09); each scope's
/// <see cref="ScopeOperation"/> says Taken, Asked with a warning, or Refused
/// as an error in the node's words.
/// </remarks>
/// <example>
/// <code>Resume-XmipScope -Scope xmip:///&lt;cluster&gt;/node/&lt;node&gt;/ReceivePort `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Resumes everything the node receives; what waited is taken
/// in.</para>
/// </example>
[Cmdlet(VerbsLifecycle.Resume, "XmipScope", SupportsShouldProcess = true)]
[OutputType(typeof(ScopeOperation))]
public sealed class ResumeXmipScopeCommand : XmipScopeCommand
{
    /// <inheritdoc />
    protected override ScopeAction Action => ScopeAction.Resume;
}
