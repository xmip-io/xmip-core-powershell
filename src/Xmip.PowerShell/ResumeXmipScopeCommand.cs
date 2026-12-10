using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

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
/// <code>Resume-XmipScope -Local xmip-&lt;cluster&gt;-&lt;node&gt; -Scope (
///     'xmip:///&lt;cluster&gt;/node/&lt;node&gt;/ReceivePort')</code>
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
