using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">The Subscriptions the cluster's nodes route
/// by.</para>
/// </summary>
/// <remarks>
/// One cmdlet for the noun (ADR-0014, amendment 2026-09-15), as <c>xmip
/// subscriptions</c> lists them. A Subscription picks a published Message up
/// and opens a Journey; it is configuration, so there is no remove. Not an
/// Event subscription (<c>Get-XmipEventSubscription</c>). Which
/// Subscriptions a call selects and in what order is
/// <see cref="SubscriptionQuery"/>'s, the one every surface asks. Objects
/// out: <see cref="SubscriptionRecord"/>. Its Pause and Resume are the
/// Subscription type's actions, piped into <c>Invoke-XmipAction -Action
/// Pause</c> or <c>-Action Resume</c>, the one cmdlet that acts on any
/// object.
/// </remarks>
/// <example>
/// <code>Get-XmipSubscription -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Every Subscription the node routes by, with its filter and where
/// it leads.</para>
/// </example>
/// <example>
/// <code>Get-XmipSubscription -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; -Name edi `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt; |
///     Invoke-XmipAction -Action Pause -Who alice -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Pauses the Subscription edi on the node: it holds what it matches and
/// picks nothing up until it is resumed.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipSubscription")]
[OutputType(typeof(SubscriptionRecord))]
public sealed class GetXmipSubscriptionCommand : XmipSurfaceCommand
{
    /// <summary>
    /// <para type="description">A scope pattern, * and ?, over each
    /// Subscription's node, or its node and name as one scope —
    /// */&lt;node&gt; is everything that node routes by, */subscription/edi* every
    /// Subscription whose name begins edi.</para>
    /// </summary>
    [Parameter(Position = 0)]
    [SupportsWildcards]
    public string? Pattern { get; set; }

    /// <summary>
    /// <para type="description">Where the drill stands: a cluster, such as
    /// xmip:///&lt;cluster&gt;, or a node, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;, and every
    /// Subscription routed by there.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    /// <summary>
    /// <para type="description">One Subscription, by its configured name on
    /// its node.</para>
    /// </summary>
    [Parameter]
    public string? Name { get; set; }

    /// <summary>
    /// <para type="description">The column to sort by: subscription, cluster,
    /// node, filter, destination, state, picked-up, held or since. Omitted,
    /// subscription.</para>
    /// </summary>
    [Parameter]
    [ArgumentCompleter(typeof(SubscriptionColumns))]
    public string? Sort { get; set; }

    /// <summary>
    /// <para type="description">Greatest first. Omitted, least first.</para>
    /// </summary>
    [Parameter]
    public SwitchParameter Descending { get; set; }

    /// <summary>What this invocation asks, in the query's words.</summary>
    public SubscriptionQuery Query()
    {
        return new SubscriptionQuery
        {
            Pattern = Pattern,
            Location = Location,
            Name = Name,
            Sort = Sort,
            Order = Descending ? "descending" : null,
        };
    }

    /// <inheritdoc />
    protected override void Process()
    {
        IReadOnlyList<SubscriptionRecord> chosen;

        try
        {
            chosen = Query().Apply(Surface.Subscriptions().Subscriptions);
        }
        catch (ArgumentException refused)
        {
            Stop(new ErrorRecord(
                new ArgumentException(English.Refusal(refused)),
                "XmipSubscriptionQueryRefused",
                ErrorCategory.InvalidArgument,
                Query()));

            return;
        }

        foreach (SubscriptionRecord entry in chosen)
        {
            WriteObject(entry);
        }
    }
}

/// <summary>What Tab offers for <c>-Sort</c>: the columns
/// <see cref="SubscriptionQuery"/> orders by, so no word list is kept
/// here.</summary>
public sealed class SubscriptionColumns : IArgumentCompleter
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

        return SubscriptionQuery.Columns
            .Where(column => column.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(column => new CompletionResult(
                column, column, CompletionResultType.ParameterValue, column));
    }
}
