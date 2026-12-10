using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

// Health at and beneath a scope, read through Xmip.Surface, the model the
// executable and the GUI read, so the cmdlet and `xmip health` answer one
// question from one surface in one way (ADR-0052 clause 1). Objects out,
// never text. Its sibling, Get-XmipScope, is in GetXmipScopeCommand.cs.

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
/// <example>
/// <code>Get-XmipHealth -Scope xmip:///&lt;cluster&gt; -Local xmip-&lt;cluster&gt;-&lt;node&gt;
/// </code>
/// <para>Every record at and beneath the cluster, worst first, from the node
/// on this machine at that local endpoint; where that node gathers its
/// cluster's view, the answer is the whole cluster's, and each record's
/// Source says so.</para>
/// </example>
/// <example>
/// <code>Get-XmipHealth -Scope 'xmip:///&lt;cluster&gt;/node/*' -Snapshot ./snapshot.xmip</code>
/// <para>Every node of the cluster, each answered on its own, from a
/// published snapshot.</para>
/// </example>
/// <example>
/// <code>
/// Get-XmipHealth -Scope xmip:///&lt;cluster&gt; -Local xmip-&lt;cluster&gt;-&lt;node&gt; -Follow
/// </code>
/// <para>The records now, then again each time the publication advances and
/// they changed, until Ctrl+C.</para>
/// </example>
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
    protected override void Process(IOperatorSurface surface)
    {
        foreach (string argument in Scope)
        {
            if (Select(surface, argument) is not { } chosen)
            {
                continue;
            }

            if (Follow)
            {
                Following(surface, chosen, (followed, now) =>
                    (IReadOnlyList<HealthRecord>)[.. now.Scopes.SelectMany(followed.Health)]);

                return;
            }

            foreach (string scope in chosen.Scopes)
            {
                IReadOnlyList<HealthRecord> records = surface.Health(scope);

                if (records.Count == 0)
                {
                    Refuse(new ErrorRecord(
                        new ItemNotFoundException(English.NothingAt(scope, surface.Source)),
                        "XmipScopeNotFound",
                        ErrorCategory.ObjectNotFound,
                        scope));

                    continue;
                }

                ClusterNamed cluster = ClusterNamed.Of(ClusterSurfaces.NameOf(surface), surface);

                foreach (HealthRecord record in records)
                {
                    WriteObject(Answered(surface, record, cluster));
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
