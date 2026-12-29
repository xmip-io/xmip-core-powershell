using System.Diagnostics.CodeAnalysis;
using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>What the cmdlets of the debugger share: which cluster's it is,
/// read, and an action of it or of a breakpoint taken.</summary>
public abstract class XmipDebuggerCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">The cluster, such as xmip:///&lt;cluster&gt;,
    /// or a node of it, whose debugger it is. Omitted, that of the node the
    /// surface reaches.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    // The debugger, or its refusal said as a non-terminating error.
    private protected bool TryRead(
        IOperatorSurface surface, [NotNullWhen(true)] out DebuggerState? state)
    {
        string node = Location ?? string.Empty;

        if (surface.TryDebugger(node, caller: null, out state, out string? refusal))
        {
            return true;
        }

        Refuse(new ErrorRecord(
            new InvalidOperationException(refusal),
            "XmipDebuggerUnread",
            ErrorCategory.ResourceUnavailable,
            node));
        return false;
    }

    // The action called name on one object, once asked, as who; what came of
    // it written out, a refusal as a non-terminating error.
    private protected void Take(
        IOperatorSurface surface, string name, IActionable one, string? who)
    {
        ActionDeclared action = RuntimeLibrary.Rules.Actions.Named(one.TypeNumber, name)
            ?? throw new InvalidOperationException($"Xmip declares no {name}");
        string target = $"{one.Target} at {one.Node}";

        if (!ShouldProcess(one.Target, action.Name))
        {
            return;
        }

        Acting(target);
        ObjectActed done = surface.Act(
            action.Id, [one], ScopeOperation.Who(who), caller: null)[0];

        if (done.Outcome == Abi.Operate.Acted.Refused)
        {
            Refuse(new ErrorRecord(
                new InvalidOperationException(done.Said),
                "XmipDebuggerRefused",
                ErrorCategory.InvalidOperation,
                done));
        }
        else if (done.Outcome == Abi.Operate.Acted.Uncertain)
        {
            Doubt(target, ActOutcomes.Said(done.Outcome, done.Said), done);
        }
        else
        {
            Acted(target, done.Said);
        }

        WriteObject(done);
    }
}
