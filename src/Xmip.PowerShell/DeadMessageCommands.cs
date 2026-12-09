using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">The Messages no Subscription matched, kept in each
/// node's Dead Message Queue, and one opened.</para>
/// </summary>
/// <remarks>
/// One cmdlet for the noun (ADR-0014, amendment 2026-09-15; ADR-0052,
/// amendment 2026-10-01), as <c>xmip dead-messages</c> lists it. Each entry
/// is an accepted Message kept in the Ledger with its receive context, its
/// gate verdicts, its promoted properties and every Subscription's decline;
/// it is not a dead
/// letter queue: a failed Message never goes there. Which entries a call
/// selects and in what order is <see cref="DeadMessageQuery"/>'s, the one
/// every surface asks. Objects out: <see cref="DeadMessageRecord"/>, a
/// table; one named by <c>-Message</c> is opened, shown as a list of
/// everything it holds. A Message there has no Journey, and its Replay is
/// the Message's action, not this cmdlet's (ADR-0052, amendment
/// 2026-12-09): an entry piped into <c>Invoke-XmipAction -Action Replay</c>
/// is replayed, with -WhatIf and -Confirm.
/// </remarks>
/// <example>
/// <code>Get-XmipDeadMessage -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Every Message the node's Dead Message Queue keeps, oldest first,
/// asked of the node on this machine at that local endpoint.</para>
/// </example>
/// <example>
/// <code>Get-XmipDeadMessage -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///     -Message 0199c3d2-5e7a-7b10-8f3e-2a6b9c4d1e05 `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>That Message opened: its gate verdicts, its promoted properties and
/// why each Subscription declined it.</para>
/// </example>
/// <example>
/// <code>Get-XmipDeadMessage -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///     -Message 0199c3d2-5e7a-7b10-8f3e-2a6b9c4d1e05 -Local xmip-&lt;cluster&gt;-&lt;node&gt; |
///     Invoke-XmipAction -Action Replay -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Once a Subscription is added or fixed, routes the Message again
/// against the node's Subscriptions of now.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipDeadMessage")]
[OutputType(typeof(DeadMessageRecord))]
public sealed class GetXmipDeadMessageCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">A scope pattern, * and ? over each entry's
    /// node, or its node and Message as one scope — */&lt;node&gt; is everything
    /// that node's queue keeps, */dead-message/0199* every Message whose
    /// identifier begins 0199.</para>
    /// </summary>
    [Parameter(Position = 0)]
    [SupportsWildcards]
    public string? Pattern { get; set; }

    /// <summary>
    /// <para type="description">Where the drill stands: a cluster, such as
    /// xmip:///&lt;cluster&gt;, or a node, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;, and every entry its queues
    /// keep.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    /// <summary>
    /// <para type="description">One Message, by its identifier, in the queue
    /// of the node at -Location.</para>
    /// </summary>
    [Parameter]
    public string? Message { get; set; }

    /// <summary>
    /// <para type="description">The column to sort by: received, message,
    /// cluster, node, receive-location or declines. Omitted, received: the
    /// oldest first.</para>
    /// </summary>
    [Parameter]
    [ArgumentCompleter(typeof(DeadMessageColumns))]
    public string? Sort { get; set; }

    /// <summary>
    /// <para type="description">Greatest first. Omitted, least first.</para>
    /// </summary>
    [Parameter]
    public SwitchParameter Descending { get; set; }

    /// <summary>What this invocation asks, in the query's words.</summary>
    public DeadMessageQuery Query()
    {
        return new DeadMessageQuery
        {
            Pattern = Pattern,
            Location = Location,
            Message = Message,
            Sort = Sort,
            Order = Descending ? "descending" : null,
        };
    }

    /// <inheritdoc />
    protected override void Process()
    {
        IReadOnlyList<DeadMessageRecord> chosen;

        try
        {
            chosen = Query().Apply(Surface.DeadMessages().DeadMessages);
        }
        catch (ArgumentException refused)
        {
            Stop(new ErrorRecord(
                new ArgumentException(English.Refusal(refused)),
                "XmipDeadMessageQueryRefused",
                ErrorCategory.InvalidArgument,
                Query()));

            return;
        }

        foreach (DeadMessageRecord entry in chosen)
        {
            // One Message named is opened: its gate verdicts, promoted
            // properties and every Subscription's decline, as xmip
            // dead-messages --message shows it.
            if (Message is { Length: > 0 })
            {
                WriteOpened(entry);
            }
            else
            {
                WriteObject(entry);
            }
        }
    }
}

/// <summary>What Tab offers for <c>-Sort</c>: the columns
/// <see cref="DeadMessageQuery"/> orders by, so no word list is kept
/// here.</summary>
public sealed class DeadMessageColumns : IArgumentCompleter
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

        return DeadMessageQuery.Columns
            .Where(column => column.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(column => new CompletionResult(
                column, column, CompletionResultType.ParameterValue, column));
    }
}
