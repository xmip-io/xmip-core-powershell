using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// Follows Xmip in the background and exposes only an atomic cached segment to
/// PowerShell's prompt function. The prompt thread never touches the runtime.
/// </summary>
/// <remarks>
/// The surface the prompt reads is stated in <c>powershell.toml</c>
/// beside the module, through the same keys and the same choice as the GUI
/// hosts and the executable (ADR-0052 clause 3); nothing is guessed from an
/// environment variable or a file in a temp directory. A document that names
/// no surface names no node, and the segment shows nothing, as posh-git
/// outside a repository.
/// </remarks>
public static class PromptMonitor
{
    /// <summary>The action the prompt's failures are audited as.</summary>
    public const string PromptAction = "prompt";

    private static readonly Lock s_gate = new();
    private static CancellationTokenSource? s_stop;
    private static Task? s_worker;
    private static XmipPromptSegment s_current = Connecting();

    // What the session said to follow, over the document's choice — a
    // snapshot, or a node on this machine or another — and which observer may
    // write the segment: one that was replaced must not overwrite what its
    // successor published.
    private static SurfaceLine s_followed = SurfaceLine.None;
    private static int s_generation;

    // How many clusters the session said are rolling beside the one followed.
    // The prompt follows one publication — a rollup over two clusters would be
    // a mood at a scope in neither tree — but it must not read as the whole
    // estate when it is half of it (ADR-0052, amendment 2026-09-20).
    private static int s_beside;

    // What this observer has seen the message path move: the one watch every
    // surface keeps between two reads (ADR-0052, amendment 2026-09-20). One
    // observer writes it, so it needs no guard beyond the generation's.
    private static FigureWatch s_watch = new();

    /// <summary>The latest cached segment; reading it cannot block.</summary>
    public static XmipPromptSegment Current => Volatile.Read(ref s_current);

    /// <summary>Begin observing once. Safe to call on repeated imports.</summary>
    public static void Start()
    {
        CancellationTokenSource? replaced;

        lock (s_gate)
        {
            if (s_worker is { IsCompleted: false })
            {
                return;
            }

            replaced = Restart();
        }

        End(replaced);
    }

    /// <summary>
    /// Follow this snapshot from now on, in place of what the document names.
    /// The shipped document follows the roll started under the cluster name
    /// it states; a roll the operator starts under another name publishes
    /// elsewhere, and on 2026-09-18 the prompt sat frozen on the one cluster
    /// while another rolled. The command
    /// that starts a roll knows the file and says so here: stated by the
    /// operator in the session, not guessed (ADR-0052 clause 3).
    /// </summary>
    public static void Follow(string snapshot)
    {
        Follow(snapshot, []);
    }

    /// <summary>
    /// Follow this snapshot, knowing these others are rolling beside it. The
    /// prompt reads one publication and says so: the segment names the cluster
    /// it is at and, where the session named more, how many it is not showing
    /// (ADR-0052, amendment 2026-09-20). Until then <c>Start-XmipTest</c>
    /// followed whichever roll started last and an operator with two could not
    /// tell the segment was one of them. The others are named, never counted
    /// from files on disk: a surface is stated (clause 3).
    /// </summary>
    /// <remarks>An array, never a span: PowerShell calls it, and PowerShell
    /// passes no span.</remarks>
    public static void Follow(string snapshot, params string[] beside)
    {
        Follow(new SurfaceLine(Snapshot: snapshot), beside);
    }

    /// <summary>
    /// Follow what <paramref name="line"/> states — a node on another machine,
    /// a node on this one, or a snapshot, by the one precedence every cmdlet
    /// takes — knowing these snapshots are rolling beside it. A node that
    /// gathers its cluster's view, a node declaring the monitoring role, is
    /// followed for the whole cluster, and the segment names the cluster,
    /// read from what every published scope shares (<see cref="SegmentRender.At"/>);
    /// a node that gathers none, that node (the design approved 2026-11-12,
    /// section 3.5). Which one the node is, its answer says, never its name.
    /// </summary>
    public static void Follow(SurfaceLine line, params string[] beside)
    {
        ArgumentNullException.ThrowIfNull(line);
        ArgumentNullException.ThrowIfNull(beside);

        CancellationTokenSource? replaced;

        lock (s_gate)
        {
            string? followed = string.IsNullOrWhiteSpace(line.Snapshot)
                ? null
                : Path.GetFullPath(line.Snapshot);
            s_followed = line with { Snapshot = followed };
            s_beside = beside
                .Where(other => !string.IsNullOrWhiteSpace(other))
                .Select(Path.GetFullPath)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .Count(other => !string.Equals(
                    other, followed, StringComparison.OrdinalIgnoreCase));
            replaced = Restart();
        }

        End(replaced);
    }

    // Under the gate: a new observer under a new generation, on the system's
    // clock — the one place the prompt's time comes from. The source it
    // replaces is the caller's to end, once out of the gate.
    private static CancellationTokenSource? Restart()
    {
        CancellationTokenSource? replaced = s_stop;
        s_stop = new CancellationTokenSource();
        int generation = Interlocked.Increment(ref s_generation);
        s_watch = new FigureWatch();
        CancellationToken stop = s_stop.Token;
        Volatile.Write(ref s_current, Connecting());
        s_worker = Task.Run(() => ObserveAsync(generation, TimeProvider.System, stop));

        return replaced;
    }

    // Outside the gate: Cancel runs what is registered on the token where it
    // is called, and none of it may wait on the gate. Only one caller holds a
    // source, taken out of the field under the gate, so it ends it once.
    private static void End(CancellationTokenSource? stop)
    {
        if (stop is not null)
        {
            stop.Cancel();
            stop.Dispose();
        }
    }

    private static void Say(int generation, XmipPromptSegment segment)
    {
        if (generation == Volatile.Read(ref s_generation))
        {
            Volatile.Write(ref s_current, segment);
        }
    }

    /// <summary>End observation. The worker owns and later disposes its surface.</summary>
    public static void Stop()
    {
        CancellationTokenSource? stop;

        lock (s_gate)
        {
            stop = s_stop;
            s_stop = null;
        }

        End(stop);
    }

    /// <summary>
    /// Nothing at all, the way posh-git says nothing outside a repository.
    /// The owner, 2026-09-18: that Xmip is connected is obvious where the
    /// prompt shows figures, so connecting, unavailable and not configured
    /// are no words on the line; they are the absence of the segment.
    /// </summary>
    public static XmipPromptSegment Nothing { get; } = new([]);

    private static XmipPromptSegment Connecting()
    {
        return Nothing;
    }

    private static async Task ObserveAsync(
        int generation, TimeProvider clock, CancellationToken stop)
    {
        IOperatorSurface? surface = null;

        // The last tick's failure, recorded once however many ticks repeat it.
        string? missed = null;

        try
        {
            surface = OpenSurface();

            await foreach (SurfaceChange _ in surface.WatchAsync(stop).ConfigureAwait(false))
            {
                try
                {
                    Publish(generation, surface, clock);
                    missed = null;
                }
                catch (Exception failure) when (failure is not OperationCanceledException)
                {
                    // One publication that could not be read is one missed
                    // tick, and the segment keeps what it said. It used to
                    // end the observer: the prompt went blank and stayed so
                    // (2026-09-18, three rolls writing one file). It is
                    // audited, once until a tick reads again (ADR-0062).
                    if (failure.Message != missed)
                    {
                        ModuleAudit.Open().Failed(PromptAction, failure);
                        missed = failure.Message;
                    }
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Remove-Module is the normal end.
        }
        catch (InvalidOperationException misconfigured)
        {
            // The document names a surface this build does not know, or a
            // snapshot with no path: SurfaceChoice refused it, as it should.
            ModuleAudit.Open().Failed(PromptAction, misconfigured);
            Say(generation, XmipPromptSegment.Plain("[Xmip misconfigured]", ConsoleColor.DarkRed));
        }
#pragma warning disable CA1031 // The observer's top: a prompt never throws, the why is audited.
        catch (Exception failure)
#pragma warning restore CA1031
        {
            // Nothing on the line, as posh-git says nothing; the why is in
            // the audit, never only absent from a screen (ADR-0062).
            ModuleAudit.Open().Failed(PromptAction, failure);
            Say(generation, Nothing);
        }
        finally
        {
            (surface as IDisposable)?.Dispose();
        }
    }

    // What the session named, stated over the document, by the one
    // precedence the executable and every cmdlet share: the document's
    // choice and the first cluster where it names several — the prompt is
    // one line (ADR-0052, amendment 2026-09-20) — else no node, said so.
    private static IOperatorSurface OpenSurface()
    {
        return ModuleSurface.Stated(Volatile.Read(ref s_followed));
    }

    private static void Publish(int generation, IOperatorSurface surface, TimeProvider clock)
    {
        ScopeIndex index = surface.Index();

        if (index.Leaves == 0)
        {
            Say(generation, Nothing);

            return;
        }

        // The letters count the message path, each stage its own figure, and
        // never the cluster's sum: until 2026-09-26 R counted every Stream
        // beneath the root, the daily backlog's drain among them.
        Figures figures = surface.MessagePath();
        FigureFlow flow = s_watch.See(figures, clock.GetUtcNow(), index.Revision);
        int beside = Volatile.Read(ref s_beside);
        // At the cluster, the prompt shows it as every surface does: its short
        // name (ADR-0028, amendment 2026-11-28).
        ClusterNamed cluster = ClusterNamed.Of(ClusterSurfaces.NameOf(surface), surface);
        XmipPromptSegment segment =
            SegmentRender.Render(index, figures, flow, s_watch.Before, beside, cluster);
        Say(generation, segment);
    }
}
