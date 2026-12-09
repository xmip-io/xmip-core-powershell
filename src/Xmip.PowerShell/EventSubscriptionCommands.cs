using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">The Event subscriptions the cluster's nodes
/// hold.</para>
/// <para type="description">An Event subscription's node is the one its
/// subscriber connected to, not the one it hears: it hears the matching
/// Events of every node of the cluster (ADR-0065, amendment 2026-10-02). The
/// links that carry them between nodes are the cluster's, not Event
/// subscriptions, and are never listed; a member a node does not hear is
/// said as a warning, one line each: "&lt;node&gt;: not hearing &lt;other&gt; since
/// &lt;time&gt;: &lt;why&gt;".</para>
/// </summary>
/// <remarks>
/// One cmdlet for the noun (ADR-0014, amendment 2026-09-15; ADR-0065,
/// amendment 2026-09-29), as <c>xmip event-subscriptions</c> lists them. Not
/// a Subscription, which picks a published Message up
/// (<c>Get-XmipSubscription</c>). Which Event subscriptions a call selects
/// and in what order is <see cref="EventSubscriptionQuery"/>'s, the one
/// every surface asks. Objects out: <see cref="EventSubscriptionRecord"/>.
/// Its Pause, Resume and Remove are the Event subscription type's actions,
/// piped into <c>Invoke-XmipAction -Action Pause</c>, <c>-Action
/// Resume</c> or <c>-Action Remove</c>, the one cmdlet that acts on any
/// object.
/// </remarks>
/// <example>
/// <code>Get-XmipEventSubscription -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Every Event subscription the node holds.</para>
/// </example>
/// <example>
/// <code>Get-XmipEventSubscription -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; -Id 2 `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt; |
///     Invoke-XmipAction -Action Pause -Who alice -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Pauses Event subscription 2 on the node: it keeps queuing and hands
/// nothing over until it is resumed.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipEventSubscription")]
[OutputType(typeof(EventSubscriptionRecord))]
public sealed class GetXmipEventSubscriptionCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">A scope pattern, * and ?, over each
    /// subscription's node and the scope its filter reaches — */&lt;node&gt;
    /// is everything that node holds.</para>
    /// </summary>
    [Parameter(Position = 0)]
    [SupportsWildcards]
    public string? Pattern { get; set; }

    /// <summary>
    /// <para type="description">Where the drill stands: a cluster, such as
    /// xmip:///&lt;cluster&gt;, or a node, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;, and every
    /// subscription held there.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    /// <summary>
    /// <para type="description">One Event subscription, by its number on its
    /// node.</para>
    /// </summary>
    [Parameter]
    public ulong? Id { get; set; }

    /// <summary>
    /// <para type="description">The column to sort by: subscriber, cluster,
    /// node, action, state, queued, delivered, missed or since. Omitted,
    /// subscriber.</para>
    /// </summary>
    [Parameter]
    [ArgumentCompleter(typeof(EventSubscriptionColumns))]
    public string? Sort { get; set; }

    /// <summary>
    /// <para type="description">Greatest first. Omitted, least first.</para>
    /// </summary>
    [Parameter]
    public SwitchParameter Descending { get; set; }

    /// <summary>What this invocation asks, in the query's words.</summary>
    public EventSubscriptionQuery Query()
    {
        return new EventSubscriptionQuery
        {
            Pattern = Pattern,
            Location = Location,
            Id = Id,
            Sort = Sort,
            Order = Descending ? "descending" : null,
        };
    }

    /// <inheritdoc />
    protected override void Process()
    {
        IReadOnlyList<EventSubscriptionRecord> chosen;
        IReadOnlyList<UnheardRecord> unheard;

        try
        {
            EventSubscriptionList listed = Surface.EventSubscriptions();
            chosen = Query().Apply(listed.EventSubscriptions);
            unheard = Query().Unheard(listed.Unheard);
        }
        catch (ArgumentException refused)
        {
            Stop(new ErrorRecord(
                new ArgumentException(English.Refusal(refused)),
                "XmipEventSubscriptionQueryRefused",
                ErrorCategory.InvalidArgument,
                Query()));

            return;
        }

        foreach (EventSubscriptionRecord entry in chosen)
        {
            WriteObject(entry);
        }

        // Read-only, on the warning stream beside the records: what the
        // nodes here do not hear, so no Event is missing silently.
        foreach (UnheardRecord gone in unheard)
        {
            WriteWarning(EventSubscriptionQuery.Line(gone));
        }
    }
}

/// <summary>What Tab offers for <c>-Sort</c>: the columns
/// <see cref="EventSubscriptionQuery"/> orders by, so no word list is kept
/// here.</summary>
public sealed class EventSubscriptionColumns : IArgumentCompleter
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

        return EventSubscriptionQuery.Columns
            .Where(column => column.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(column => new CompletionResult(
                column, column, CompletionResultType.ParameterValue, column));
    }
}
