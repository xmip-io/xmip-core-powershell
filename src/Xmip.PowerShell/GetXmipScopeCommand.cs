using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

// The cmdlets that reach a running Xmip. ADR-0027 said the three that describe
// the binding (GetXmipAbiCommand.cs) talk to no runtime; this one and those
// like it read through Xmip.Surface, the model the executable and the GUI
// read, so a cmdlet and `xmip` answer one question from one surface in one way
// (ADR-0052 clause 1). Objects out, never text.

/// <summary>
/// <para type="synopsis">One scope as a row of the tree: its mood and what it
/// means, the leaf that explains it and that leaf's evidence, its six figures
/// and the pressure on what a node bounds, and on a node's row what the node
/// is for.</para>
/// </summary>
/// <remarks>
/// The drill, in PowerShell: the same <see cref="ScopeItem"/> <c>xmip
/// show</c> and <c>list</c> render and the web views draw (ADR-0052). With no
/// scope it is the cluster; a wildcard names several, so
/// <c>-Scope xmip:///&lt;cluster&gt;/*</c> is every scope directly beneath the cluster,
/// worst first — the topmost matches — and a row's <c>Worst</c> is the next
/// scope to ask about on the way to the cause. Until 2026-09-26 the module
/// had no row and no figure: <c>Get-XmipHealth</c> answered with every leaf
/// beneath a scope, thousands for one node. A row's <c>MoodMeaning</c> is
/// what its mood means, the runtime's sentence (<c>observe::Health::meaning</c>)
/// a screen gives as the mood's tooltip beside the evidence, which
/// <c>Format-List</c> shows. A row's <c>Pressure</c> is the
/// pressure on what a node bounds at and beneath it (ADR-0076 clause 5),
/// said beneath its six figures; its <c>Published</c> lists each figure with
/// its <c>Meaning</c>, so <c>-Scope &lt;node&gt;/pressure/*</c> drills from a
/// Stressed resource's evidence to the figures that made it so. A node's row carries its
/// <c>Purpose</c>, each role it declares with its meaning, a line each
/// (ADR-0056, amendment 2026-11-13).
/// <para>A Send Port's row says, in its evidence, how many Messages failed
/// there and the last with why (runtime-model.md section 13). The Messages
/// that failed are a parameter here rather than a cmdlet of their own:
/// <c>-FailedMessage</c> lists every one at or beneath the scope, a page of
/// each Port from <c>-Offset</c>, at most <c>-Limit</c>, as <c>xmip
/// message</c> lists them. Each is a Journey, and its Resume and Dismiss are
/// the Journey type's actions, piped into <c>Invoke-XmipAction -Action
/// Resume</c> or <c>-Action Dismiss</c>, the one cmdlet that acts on any
/// object. A Message that failed at a Work Process is acted on the same way
/// at the node that runs it (runtime-model.md section 22; ADR-0066,
/// amendment 2026-11-25), as <c>Get-XmipInstance</c> lists it.</para>
/// <para>A Journey paused at a breakpoint of the debugger is a parameter here
/// too: <c>-PausedJourney</c> lists each, and with <c>-Id</c> opens
/// one. Its Resume is <c>Invoke-XmipAction</c>'s, at any node of the
/// cluster.</para>
/// </remarks>
/// <example>
/// <code>
/// Get-XmipScope -Scope 'xmip:///&lt;cluster&gt;/node/*' -Local xmip-&lt;cluster&gt;-&lt;node&gt;
/// </code>
/// <para>Every node of the cluster as a row, worst first: its mood and what
/// it means, its worst leaf and that leaf's evidence, its figures and the
/// pressure on what it bounds.</para>
/// </example>
/// <example>
/// <code>$local = @{ Local = 'xmip-&lt;cluster&gt;-&lt;node&gt;' }
/// Get-XmipScope -Scope xmip:///&lt;cluster&gt;/node/&lt;node&gt; -FailedMessage @local</code>
/// <para>Every Message that failed at a Send Port of the node, a page of
/// each Port.</para>
/// </example>
/// <example>
/// <code>$local = @{ Local = 'xmip-&lt;cluster&gt;-&lt;node&gt;' }
/// $invoices = 'xmip:///&lt;cluster&gt;/node/&lt;node&gt;/SendPort/invoices'
/// Get-XmipScope -Scope $invoices -FailedMessage @local |
///     Invoke-XmipAction -Action Resume @local</code>
/// <para>Resumes every Message that failed at the Send Port invoices, each
/// from its last checkpoint.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipScope", DefaultParameterSetName = ReadSet)]
[OutputType(typeof(ScopeItem), ParameterSetName = [ReadSet])]
[OutputType(typeof(XmipFailedMessageRecord), ParameterSetName = [FailedSet])]
[OutputType(typeof(XmipPausedJourneyRecord), ParameterSetName = [PausedSet])]
[OutputType(typeof(XmipOpenedJourney), ParameterSetName = [OpenedSet])]
public sealed class GetXmipScopeCommand : XmipSurfaceCommand
{
    private const string ReadSet = "Read";
    private const string FailedSet = "Failed";
    private const string PausedSet = "Paused";
    private const string OpenedSet = "Opened";

    /// <summary>
    /// <para type="description">The Xmip URI to describe, such as
    /// xmip:///&lt;cluster&gt;, or a wildcard over the scopes that exist, such
    /// as xmip:///&lt;cluster&gt;/node/*.
    /// Omitted, the cluster the surface publishes.</para>
    /// </summary>
    [Parameter(Position = 0, ValueFromPipeline = true, ValueFromPipelineByPropertyName = true)]
    [Alias("Node")]
    [SupportsWildcards]
    public string[] Scope { get; set; } = [];

    /// <summary>
    /// <para type="description">Keep answering: the rows now, then again each
    /// time the publication advances and they changed, until Ctrl+C — what
    /// xmip --follow does. A wildcard is matched again at every change.
    /// Follows the first scope named.</para>
    /// </summary>
    [Parameter(ParameterSetName = ReadSet)]
    public SwitchParameter Follow { get; set; }

    /// <summary>
    /// <para type="description">The Messages that failed at the Send Ports at
    /// or beneath the scope, oldest first, each with its Send Port and why:
    /// read from Xmip Storage where the node runs in this process, or the
    /// oldest of each Port its publication carries, its
    /// <c>[tuning] failed_window</c>, a hundred by default. How many wait at
    /// each Port, and where its next page starts, are said with -Verbose.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = FailedSet)]
    public SwitchParameter FailedMessage { get; set; }

    /// <summary>
    /// <para type="description">Where each Send Port's page starts, 0 the
    /// oldest when omitted. Read from Xmip Storage, a place in the Port's
    /// index of failed Messages, as the last page's next said; read from a
    /// publication, which carries only its node's window and no places in
    /// the index, a place in the Port's queue, and no next follows.</para>
    /// </summary>
    [Parameter(ParameterSetName = FailedSet)]
    public ulong Offset { get; set; }

    /// <summary>
    /// <para type="description">The most Messages of each Send Port. A
    /// hundred when omitted.</para>
    /// </summary>
    [Parameter(ParameterSetName = FailedSet)]
    public uint Limit { get; set; }

    /// <summary>
    /// <para type="description">The Journeys paused at a breakpoint of the
    /// debugger, in the order they paused, of the cluster the scope is or its
    /// node is in. Each is resumed by Invoke-XmipAction -Action Resume.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = PausedSet)]
    [Parameter(Mandatory = true, ParameterSetName = OpenedSet)]
    public SwitchParameter PausedJourney { get; set; }

    /// <summary>
    /// <para type="description">One paused Journey, by its identifier: opened,
    /// with its Message's Context, properties and Sections and a page of one
    /// Section's content. It shows what the Message carries, so the node
    /// grants it to a Developer.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = OpenedSet)]
    public string Id { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">Which Section's content -Id shows, counted
    /// from 0, the first when omitted.</para>
    /// </summary>
    [Parameter(ParameterSetName = OpenedSet)]
    [ValidateRange(ValidateRangeKind.NonNegative)]
    public int Section { get; set; }

    /// <summary>
    /// <para type="description">Which page of that content, counted from 0, the
    /// first when omitted.</para>
    /// </summary>
    [Parameter(ParameterSetName = OpenedSet)]
    public uint Page { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        if (PausedJourney)
        {
            Paused(surface);

            return;
        }

        if (ParameterSetName == FailedSet)
        {
            Failed(surface);

            return;
        }

        foreach (string argument in Scope.Length == 0 ? [string.Empty] : Scope)
        {
            if (Select(surface, argument) is not { } chosen)
            {
                continue;
            }

            if (Follow)
            {
                Following(surface, chosen, ScopeItem.Selected);

                return;
            }

            // A pattern names each topmost scope it matched, worst first, as a
            // level of the tree reads; a literal scope is the one row.
            IReadOnlyList<ScopeItem> rows = ScopeItem.Selected(surface, chosen);

            foreach (ScopeItem row in rows)
            {
                WriteObject(row);
            }

            if (rows.Count == 0)
            {
                Refuse(new ErrorRecord(
                    new ItemNotFoundException(
                        English.NothingAt(chosen.Argument, surface.Source)),
                    "XmipScopeNotFound",
                    ErrorCategory.ObjectNotFound,
                    chosen.Argument));
            }
        }
    }

    // The Journeys paused in each cluster named, by its scope or a node's, or
    // the one -Id names opened; a refusal as a non-terminating error.
    private void Paused(IOperatorSurface surface)
    {
        foreach (string scope in Scope.Length == 0 ? [string.Empty] : Scope)
        {
            if (!surface.TryDebugger(
                scope, caller: null, out DebuggerState? state, out string? refusal))
            {
                Unread(refusal, scope);
                continue;
            }

            foreach (XmipPausedJourneyRecord one in state.Paused)
            {
                if (ParameterSetName == PausedSet)
                {
                    WriteObject(one);
                }
                else if (string.Equals(
                    one.Journey, Id, StringComparison.OrdinalIgnoreCase))
                {
                    Open(surface, one);
                    return;
                }
            }

            if (ParameterSetName == OpenedSet)
            {
                Unread($"REFUSED: the Journey {Id} is not paused", Id);
            }
        }
    }

    private void Open(IOperatorSurface surface, XmipPausedJourneyRecord one)
    {
        if (surface.TryPausedJourney(
            one, (Section, Page), caller: null, out XmipOpenedJourney? opened, out string? refusal))
        {
            WriteObject(opened);
        }
        else
        {
            Unread(refusal, one.Journey);
        }
    }

    private void Unread(string refusal, string target)
    {
        Refuse(new ErrorRecord(
            new InvalidOperationException(refusal),
            "XmipPausedJourneyUnread",
            ErrorCategory.ResourceUnavailable,
            target));
    }

    // The Messages that failed at or beneath each scope named — the cluster
    // the surface publishes where none is — one row each, and only for an
    // answer: a surface that cannot list them, or asked and was not answered,
    // says so as a non-terminating error in the words xmip says it with.
    private void Failed(IOperatorSurface surface)
    {
        foreach (string scope in Scope.Length == 0 ? [surface.Root()] : Scope)
        {
            XmipFailedMessageList failed = surface.FailedMessages(scope, Offset, Limit);

            if (FailedMessageError.Of(failed, scope, surface.Source) is { } unlisted)
            {
                Refuse(unlisted);
                continue;
            }

            foreach (XmipFailedMessagePort port in failed.Ports)
            {
                if (port.Blocked)
                {
                    WriteWarning(Blocking(port));
                }

                WriteVerbose(
                    $"{port.Node} Send Port {port.SendPort}: {port.Count} failed in its queue"
                    + (port.Next is { } next
                        ? $"; the next page from -Offset {next}"
                        : string.Empty));

                foreach (XmipFailedMessageRecord journey in port.Messages)
                {
                    WriteObject(journey);
                }
            }
        }
    }

    // A blocked key, said loud: every Message of its key waits behind the
    // first that failed until it is resumed or dismissed (ADR-0024,
    // amendment 2026-10-27).
    private static string Blocking(XmipFailedMessagePort port)
    {
        return $"{port.Node} Send Port {port.SendPort} blocks its sequence: every Message of "
            + "its key waits behind the first that failed until it is resumed or dismissed";
    }
}
