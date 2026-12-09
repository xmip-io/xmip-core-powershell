using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

// The cmdlets that reach a running Xmip. ADR-0027 said the three in
// Commands.cs describe the binding and none of them talks to a runtime; these
// read through Xmip.Surface, the model the executable and the GUI read, so a
// cmdlet and `xmip` answer one question from one surface in one way
// (ADR-0052 clause 1). Objects out, never text.

/// <summary>
/// <para type="synopsis">Health at and beneath a scope.</para>
/// </summary>
/// <remarks>
/// Worst first. Each record is the publisher's own — a state, how far from
/// healthy, the one line of evidence, and when it was observed, so a stalled
/// publisher is not mistaken for an idle estate (ADR-0027 clause 6). The
/// surface is the one <c>xmip health</c> reads, and a scope may be a
/// wildcard, answered for each topmost scope it names and never rolled up
/// together (ADR-0041).
/// </remarks>
[Cmdlet(VerbsCommon.Get, "XmipHealth")]
[OutputType(typeof(HealthRecord))]
public sealed class GetXmipHealthCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">The Xmip URI to ask about, such as
    /// xmip:///&lt;cluster&gt;, or a wildcard over the scopes that exist, such
    /// as xmip:///&lt;cluster&gt;/node/*. Everything beneath each is included.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
    [SupportsWildcards]
    public string[] Scope { get; set; } = [];

    /// <summary>
    /// <para type="description">Keep answering: the records now, then again
    /// each time the publication advances and they changed, until Ctrl+C —
    /// what xmip health --follow does. A wildcard is matched again at
    /// every change. Follows the first scope named.</para>
    /// </summary>
    [Parameter]
    public SwitchParameter Follow { get; set; }

    /// <inheritdoc />
    protected override void Process()
    {
        foreach (string argument in Scope)
        {
            if (Select(argument) is not { } chosen)
            {
                continue;
            }

            if (Follow)
            {
                Following(chosen, (surface, now) =>
                    (IReadOnlyList<HealthRecord>)[.. now.Scopes.SelectMany(surface.Health)]);

                return;
            }

            foreach (string scope in chosen.Scopes)
            {
                IReadOnlyList<HealthRecord> records = Surface.Health(scope);

                if (records.Count == 0)
                {
                    Refuse(new ErrorRecord(
                        new ItemNotFoundException(English.NothingAt(scope, Surface.Source)),
                        "XmipScopeNotFound",
                        ErrorCategory.ObjectNotFound,
                        scope));

                    continue;
                }

                ClusterNamed cluster = ClusterNamed.Of(ClusterSurfaces.NameOf(Surface), Surface);

                foreach (HealthRecord record in records)
                {
                    WriteObject(Answered(Surface, record, cluster));
                }
            }
        }
    }

    // The record with where its work came from and went, From and To, as
    // the runtime says them (ADR-0052, amendment 2026-11-11), and where it
    // was read, Source, as xmip health says it: at a node that gathers its
    // cluster's view, who gathered it and how many nodes it reached; and the
    // cluster as every surface shows it, Cluster, its short name, and
    // ClusterTitle, what its tooltip carries (ADR-0028, amendment 2026-11-28).
    private static PSObject Answered(
        IOperatorSurface surface, HealthRecord record, ClusterNamed cluster)
    {
        FromTo path = surface.FromTo(record.Scope);
        PSObject row = PSObject.AsPSObject(record);

        row.Properties.Add(new PSNoteProperty("From", path.From));
        row.Properties.Add(new PSNoteProperty("To", path.To));
        row.Properties.Add(new PSNoteProperty("Source", surface.Source));
        row.Properties.Add(new PSNoteProperty("Cluster", cluster.Shown));
        row.Properties.Add(new PSNoteProperty("ClusterTitle", cluster.Title));

        return row;
    }
}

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
/// that failed and the acts on one are parameters here rather than cmdlets
/// of their own: <c>-FailedMessage</c> lists every one at or beneath the
/// scope, a page of each Port from <c>-Offset</c>, at most <c>-Limit</c>, as
/// <c>xmip message</c> lists them; <c>-Journey &lt;id&gt; -Retry</c> or
/// <c>-Dismiss</c>, with -WhatIf and -Confirm, on the Send Port's scope or
/// its node's, emits the <see cref="MessageOperation"/> <c>xmip
/// message</c> renders. A Message that failed at a Work Process is acted on
/// the same way at the node that runs it (runtime-model.md section 22;
/// ADR-0066, amendment 2026-11-25), as <c>Get-XmipInstance</c> lists
/// it.</para>
/// </remarks>
[Cmdlet(
    VerbsCommon.Get, "XmipScope",
    DefaultParameterSetName = ReadSet,
    SupportsShouldProcess = true)]
[OutputType(typeof(ScopeItem), ParameterSetName = [ReadSet])]
[OutputType(typeof(MessageOperation), ParameterSetName = [RetrySet, DismissSet])]
[OutputType(typeof(FailedMessageRecord), ParameterSetName = [FailedSet])]
public sealed class GetXmipScopeCommand : XmipSurfaceCommand
{
    private const string ReadSet = "Read";
    private const string FailedSet = "Failed";
    private const string RetrySet = "Retry";
    private const string DismissSet = "Dismiss";

    /// <summary>
    /// <para type="description">The Xmip URI to describe, such as
    /// xmip:///&lt;cluster&gt;, or a wildcard over the scopes that exist, such
    /// as xmip:///&lt;cluster&gt;/node/*.
    /// Omitted, the cluster the surface publishes. With -Journey, the one
    /// Send Port's scope where its Message is said to have failed, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;/SendPort/&lt;Port&gt;, or its node's;
    /// for a Message that failed at a Work Process, the node that runs it. A
    /// failed Message piped in gives its Node.</para>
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
    /// <para type="description">The Journey of a Message that failed, by its identifier,
    /// as its Send Port's row or Get-XmipInstance says it: the one -Retry or
    /// -Dismiss acts on. A failed Message piped in gives its own.</para>
    /// </summary>
    [Parameter(
        Mandatory = true, ValueFromPipelineByPropertyName = true, ParameterSetName = RetrySet)]
    [Parameter(
        Mandatory = true, ValueFromPipelineByPropertyName = true, ParameterSetName = DismissSet)]
    public string? Journey { get; set; }

    /// <summary>
    /// <para type="description">Send the Message again, its tries begun anew,
    /// from the end of its Send Port's queue — or from its place, where it
    /// blocks its sequence. At a Work Process, its turn is taken again from
    /// where its Instance stood.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = RetrySet)]
    public SwitchParameter Retry { get; set; }

    /// <summary>
    /// <para type="description">Give the Message up: written Dismissed, its
    /// history, Message and Stream kept, and taken out of its Send Port's or
    /// Work Process's queue; at a Work Process, the Instance it failed
    /// ends.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = DismissSet)]
    public SwitchParameter Dismiss { get; set; }

    /// <summary>
    /// <para type="description">Who acts on the Message, as the node's audit
    /// records it. The current user when omitted.</para>
    /// </summary>
    [Parameter(ParameterSetName = RetrySet)]
    [Parameter(ParameterSetName = DismissSet)]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override void Process()
    {
        if (ParameterSetName == FailedSet)
        {
            Failed();

            return;
        }

        if (ParameterSetName != ReadSet)
        {
            Act(ParameterSetName == RetrySet ? MessageAct.Retry : MessageAct.Dismiss);

            return;
        }

        foreach (string argument in Scope.Length == 0 ? [string.Empty] : Scope)
        {
            if (Select(argument) is not { } chosen)
            {
                continue;
            }

            if (Follow)
            {
                Following(chosen, ScopeItem.Selected);

                return;
            }

            // A pattern names each topmost scope it matched, worst first, as a
            // level of the tree reads; a literal scope is the one row.
            IReadOnlyList<ScopeItem> rows = ScopeItem.Selected(Surface, chosen);

            foreach (ScopeItem row in rows)
            {
                WriteObject(row);
            }

            if (rows.Count == 0)
            {
                Refuse(new ErrorRecord(
                    new ItemNotFoundException(
                        English.NothingAt(chosen.Argument, Surface.Source)),
                    "XmipScopeNotFound",
                    ErrorCategory.ObjectNotFound,
                    chosen.Argument));
            }
        }
    }

    // The Messages that failed at or beneath each scope named — the cluster
    // the surface publishes where none is — one row each, and only for an
    // answer: a surface that cannot list them, or asked and was not answered,
    // says so as a non-terminating error in the words xmip says it with.
    private void Failed()
    {
        foreach (string scope in Scope.Length == 0 ? [Surface.Root()] : Scope)
        {
            FailedMessageList failed = Surface.FailedMessages(scope, Offset, Limit);

            if (FailedMessageError.Of(failed, scope, Surface.Source) is { } unlisted)
            {
                Refuse(unlisted);
                continue;
            }

            foreach (FailedMessagePort port in failed.Ports)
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

                foreach (FailedMessageRecord journey in port.Messages)
                {
                    WriteObject(journey);
                }
            }
        }
    }

    // A blocked key, said loud: every Message of its key waits behind the
    // first that failed until it is retried or dismissed (ADR-0024,
    // amendment 2026-10-27).
    private static string Blocking(FailedMessagePort port)
    {
        return $"{port.Node} Send Port {port.SendPort} blocks its sequence: every Message of "
            + "its key waits behind the first that failed until it is retried or dismissed";
    }

    // An act names one Message on one scope, no wildcard: the node that sends
    // its Send Port or runs its Work Process, or the Port's scope beneath it.
    private void Act(MessageAct act)
    {
        string journey = Journey ?? string.Empty;
        string target = $"the Message of the Journey {journey} at {string.Join(", ", Scope)}";

        if (Scope is not [var scope] || WildcardPattern.ContainsWildcardCharacters(scope))
        {
            Refuse(new ErrorRecord(
                new ArgumentException(
                    $"REFUSED: to {MessageOperation.Word(act)} {target}, name one scope: the "
                    + "Send Port's, such as xmip:///<cluster>/node/<node>/SendPort/<Port>, or the "
                    + "node's that sends it or runs its Work Process."),
                "XmipMessageScopeRefused",
                ErrorCategory.InvalidArgument,
                target));

            return;
        }

        if (!ShouldProcess(target, MessageOperation.Word(act)))
        {
            return;
        }

        Acting(target);
        MessageOperation done =
            Surface.Act(scope, journey, act, ScopeOperation.Who(Who), caller: null);

        if (done.Outcome == ActOutcome.Refused)
        {
            Refuse(new ErrorRecord(
                new InvalidOperationException(done.Result),
                "XmipMessageActRefused",
                ErrorCategory.InvalidOperation,
                target));

            return;
        }

        if (done.Outcome == ActOutcome.Asked)
        {
            WriteWarning(done.Result);
        }

        Acted(target, done.Result);
        WriteObject(done);
    }
}
