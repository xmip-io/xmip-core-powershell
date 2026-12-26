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
    protected override void Process(IOperatorSurface surface)
    {
        ArgumentNullException.ThrowIfNull(surface);

        foreach (string argument in Scope)
        {
            if (Select(surface, argument) is not { } chosen)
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
                ScopeOperation operation = surface.Control(scope, Action, Actor, caller: null);

                if (operation.Outcome == Abi.Operate.Acted.Refused)
                {
                    Refuse(new ErrorRecord(
                        new InvalidOperationException(operation.Result),
                        "XmipScopeOperationRefused",
                        ErrorCategory.InvalidOperation,
                        scope));

                    continue;
                }

                if (operation.Outcome == Abi.Operate.Acted.Uncertain)
                {
                    Doubt(scope, operation.Result, scope);
                    WriteObject(operation);

                    continue;
                }

                if (operation.Outcome == Abi.Operate.Acted.Asked)
                {
                    WriteWarning(operation.Result);
                }

                Acted(scope, operation.Result);
                WriteObject(operation);
            }
        }
    }
}
