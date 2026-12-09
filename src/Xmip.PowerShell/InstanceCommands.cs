using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">The Instances of each Work Process, one opened with
/// its history of Messages, and the Messages that failed in its
/// queue.</para>
/// </summary>
/// <remarks>
/// One cmdlet for the noun (runtime-model.md section 22; ADR-0066, amendment
/// 2026-11-25), as <c>xmip instances</c> takes it: each Instance headed by
/// its kind, its Work Process's name, then its identifier, its
/// <c>Heading</c>, with what each part is beside it, its
/// <c>HeadingTitle</c> (ADR-0066, amendment 2026-12-08); running, waiting
/// for a Message of its key until its deadline, failed with its code and
/// why, dismissed or completed, with when it started, how long it ran, its
/// own values and turns. Every Instance chosen is written newest started
/// first, across Work Processes and nodes, or as <c>-Sort</c> and
/// <c>-Order</c> ask, the identifier breaking a tie (ADR-0066, amendment
/// 2026-12-08; the owner: "The instances, sorted by id does not help"). An
/// Instance takes no act of its own: a Message that failed at a Work Process
/// is retried or dismissed as every failed Message is, by
/// <c>Get-XmipScope -Scope &lt;node&gt; -Journey &lt;id&gt; -Retry</c> or
/// <c>-Dismiss</c>, its Journey the record's <c>FailedBy</c> or, with
/// <c>-FailedMessage</c>, each failed Message's <c>Journey</c>. Which a call
/// selects is <see cref="WorkProcessInstanceQuery"/>'s, the one every .NET
/// surface asks. Objects out: <see cref="WorkProcessInstanceRecord"/>, a table,
/// one named by <c>-Instance</c> opened as a list of everything it holds, or
/// <see cref="FailedMessageRecord"/>.
/// </remarks>
/// <example>
/// <code>Get-XmipInstance -WorkProcess 'Order in parts' `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>The Instances of the Work Process Order in parts on every node that
/// runs it, newest started first.</para>
/// </example>
/// <example>
/// <code>Get-XmipInstance -Instance 0199c3d2-6a10-7c44-9e21-5b8f0d3a7e19 `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>That Instance opened: its values, each Correlation it holds a key in
/// and its history of Messages.</para>
/// </example>
/// <example>
/// <code>Get-XmipInstance -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; -FailedMessage `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>The Messages that failed in the queue of each Work Process the node
/// runs, each with the Journey to retry or dismiss.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipInstance", DefaultParameterSetName = ListSet)]
[OutputType(typeof(WorkProcessInstanceRecord), ParameterSetName = [ListSet])]
[OutputType(typeof(FailedMessageRecord), ParameterSetName = [FailedSet])]
public sealed class GetXmipInstanceCommand : XmipSurfaceCommand
{
    private const string ListSet = "List";
    private const string FailedSet = "Failed";

    /// <summary>
    /// <para type="description">One Work Process, by its configured name.
    /// Omitted, every one.</para>
    /// </summary>
    [Parameter(Position = 0)]
    public string? WorkProcess { get; set; }

    /// <summary>
    /// <para type="description">Where the drill stands: a cluster, such as
    /// xmip:///&lt;cluster&gt;, or a node, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;, and every Work Process run at
    /// or beneath it.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    /// <summary>
    /// <para type="description">One Instance, by its identifier: opened, its
    /// values and its history of Messages shown as a list.</para>
    /// </summary>
    [Parameter(ParameterSetName = ListSet)]
    public string? Instance { get; set; }

    /// <summary>
    /// <para type="description">The column to sort by: started, name — its
    /// kind and Work Process — state or duration. Omitted, started: the newest
    /// first.</para>
    /// </summary>
    [Parameter(ParameterSetName = ListSet)]
    [ArgumentCompleter(typeof(InstanceColumns))]
    public string? Sort { get; set; }

    /// <summary>
    /// <para type="description">ascending or descending. Omitted, the column's
    /// own: greatest first for started and duration, from the start of the
    /// alphabet for name and state.</para>
    /// </summary>
    [Parameter(ParameterSetName = ListSet)]
    [ValidateSet("ascending", "descending")]
    public string? Order { get; set; }

    /// <summary>
    /// <para type="description">The Messages that failed in each Work
    /// Process's queue, oldest first, each with why: the Journey Get-XmipScope
    /// -Journey retries or dismisses on the node. How many wait in each queue
    /// is said with -Verbose.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = FailedSet)]
    public SwitchParameter FailedMessage { get; set; }

    /// <summary>What this invocation asks, in the query's words.</summary>
    public WorkProcessInstanceQuery Query()
    {
        return new WorkProcessInstanceQuery
        {
            Location = Location,
            WorkProcess = WorkProcess,
            Instance = Instance,
            Sort = Sort,
            Order = Order,
        };
    }

    /// <inheritdoc />
    protected override void Process()
    {
        WorkProcessInstanceList listed = Surface.WorkProcessInstances();
        WorkProcessInstanceQuery query = Query();
        IReadOnlyList<WorkProcessInstances> chosen;
        IReadOnlyList<(WorkProcessInstances Process, WorkProcessInstanceRecord Instance)> ordered;

        try
        {
            chosen = query.Apply(listed);
            ordered = query.Ordered(listed);
        }
        catch (ArgumentException refused)
        {
            Stop(new ErrorRecord(
                new ArgumentException(English.Refusal(refused)),
                "XmipInstanceQueryRefused",
                ErrorCategory.InvalidArgument,
                query));

            return;
        }

        foreach (WorkProcessInstances process in chosen)
        {
            WriteVerbose(
                $"{process.Node} Work Process {process.WorkProcess}: "
                + $"{process.Instances.Count} Instance(s), {process.FailedCount} failed in its "
                + "queue");

            if (FailedMessage)
            {
                foreach (FailedMessageRecord failed in process.Failed)
                {
                    WriteObject(failed);
                }
            }
        }

        if (!FailedMessage)
        {
            foreach ((_, WorkProcessInstanceRecord one) in ordered)
            {
                // One Instance named is opened, as xmip instances --instance
                // shows it.
                if (Instance is { Length: > 0 })
                {
                    WriteOpened(one);
                }
                else
                {
                    WriteObject(one);
                }
            }
        }

        if (!FailedMessage && Instance is { Length: > 0 } && chosen.Count == 0)
        {
            Refuse(new ErrorRecord(
                new ItemNotFoundException($"REFUSED: no Instance {Instance} is listed."),
                "XmipInstanceNotFound",
                ErrorCategory.ObjectNotFound,
                Instance));
        }
    }
}

/// <summary>What Tab offers for <c>-Sort</c>: the columns
/// <see cref="WorkProcessInstanceQuery"/> orders by, so no word list is kept
/// here.</summary>
public sealed class InstanceColumns : IArgumentCompleter
{
    /// <inheritdoc />
    public IEnumerable<CompletionResult> CompleteArgument(
        string commandName,
        string parameterName,
        string wordToComplete,
        System.Management.Automation.Language.CommandAst commandAst,
        System.Collections.IDictionary fakeBoundParameters)
    {
        string typed = (wordToComplete ?? string.Empty).Trim('\'', '"');

        return WorkProcessInstanceQuery.Columns
            .Where(column => column.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(column => new CompletionResult(
                column, column, CompletionResultType.ParameterValue, column));
    }
}
