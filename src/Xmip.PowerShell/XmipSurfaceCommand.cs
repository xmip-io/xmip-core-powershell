using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// What every cmdlet that reads a scope shares: the surface it reads and the
/// scopes an operator named. The surface is the one <c>xmip</c> would
/// read — <c>-Remote</c>, then <c>-Local</c>, then <c>-Snapshot</c>, then
/// <c>powershell.toml</c> beside the module
/// (<see cref="SurfaceChoice.Stated"/>, ADR-0052 clause 1), a node on this
/// machine or another followed over gRPC at its operate listener (ADR-0014,
/// amendment 2026-10-13) — and a scope may
/// be a wildcard over the scopes that exist, selected by the one
/// <see cref="ScopeSelection"/> the executable uses (ADR-0059 clause 7).
/// Until 2026-09-24 every cmdlet demanded a library path, loaded the binding
/// itself and took a scope literally; the executable did none of that.
/// <para>The surface opens in <c>BeginProcessing</c>, or the pipeline ends
/// there; each record and the end are handed it (<see cref="Process(IOperatorSurface)"/>,
/// <see cref="Finish(IOperatorSurface)"/>), so no cmdlet reads one that is
/// not open. A stop is the pipeline's own (<see cref="Cmdlet.PipelineStopToken"/>).
/// The surface is released when PowerShell disposes the cmdlet, however its
/// pipeline ended.</para>
/// </summary>
public abstract class XmipSurfaceCommand : XmipCommand, IDisposable
{
    private IOperatorSurface? _surface;

    // How many follows are reading the surface.
    private int _following;

    /// <summary>
    /// <para type="description">The runtime's native library to load, the one
    /// exporting xmip_operate_v1, which reads the module's document: what
    /// the surface calls the runtime through, its gRPC client among it. It
    /// chooses no surface. Omitted, it is found by the one rule:
    /// XMIP_RUNTIME_LIBRARY, else beside the module.</para>
    /// </summary>
    [Parameter]
    public string? Library { get; set; }

    /// <summary>
    /// <para type="description">A node on this machine to follow, at its local
    /// endpoint as its [operate] local names it, such as xmip-node1: gRPC on a
    /// named pipe on Windows and a Unix domain socket elsewhere, the node
    /// taking every act as the user this session runs as (ADR-0014, amendment
    /// 2026-10-13). On Linux and macOS the socket is in its node's folder in
    /// /run/xmip or /var/run/xmip, or in the folder XMIP_RUNTIME_DIRECTORY
    /// names for a node no service manager started, which this session must
    /// name as the node's did (ADR-0014, amendment 2026-11-15). At a node
    /// that gathers its cluster's view, one declaring
    /// the monitoring role, the answer is the whole cluster's, and the Source
    /// of each Get-XmipHealth record says who gathered it and how many nodes
    /// it reached.</para>
    /// </summary>
    [Parameter]
    public string? Local { get; set; }

    /// <summary>
    /// <para type="description">One published snapshot to read — one
    /// cluster's — over the document.</para>
    /// </summary>
    [Parameter]
    public string? Snapshot { get; set; }

    /// <summary>
    /// <para type="description">A node on another machine to follow, at its
    /// operate address such as node1:7401, over everything else: gRPC inside
    /// Xmip's mutual TLS, presenting and trusting what powershell.toml or
    /// XMIP_CERTIFICATE, XMIP_PRIVATE_KEY and XMIP_TRUST_ANCHOR name
    /// (ADR-0014, amendment 2026-10-12; ADR-0063). At a node that gathers its
    /// cluster's view, the answer is the whole cluster's, as with -Local.</para>
    /// </summary>
    [Parameter]
    public string? Remote { get; set; }

    /// <summary>
    /// What one argument selects on <paramref name="surface"/>, or null after
    /// writing the refusal when a pattern names nothing — a non-terminating
    /// error, so the next argument is still answered.
    /// </summary>
    protected ScopeSelection? Select(IOperatorSurface surface, string argument)
    {
        ScopeSelection? chosen = ScopeSelection.Of(surface, argument, out string refusal);

        if (chosen is null)
        {
            Refuse(new ErrorRecord(
                new ItemNotFoundException(refusal),
                "XmipScopePatternUnmatched",
                ErrorCategory.ObjectNotFound,
                argument));
        }

        return chosen;
    }

    /// <inheritdoc />
    protected override void Begin()
    {
        SurfaceLine line = new(Remote, Resolved(Snapshot), Resolved(Library), Local);

        _surface = ModuleSurface.Answering(line, out string reason);

        if (_surface is null)
        {
            Stop(new ErrorRecord(
                new InvalidOperationException(reason),
                "XmipSurfaceUnavailable",
                ErrorCategory.ResourceUnavailable,
                line));
        }

        // A cmdlet is one answer: every question it asks of a node, one for
        // each record it writes among them, is answered from one reading,
        // as xmip reads once (ListenerOperator.Hold); -Follow reads again
        // at each telling.
        (_surface as ListenerOperator)?.Hold();
    }

    /// <inheritdoc />
    protected sealed override void Process()
    {
        // Open from Begin on, or the pipeline ended there; a stop may have
        // released it since, and then there is nothing to answer.
        if (_surface is { } surface)
        {
            Process(surface);
        }
    }

    /// <summary>What <c>ProcessRecord</c> does, on the open surface.</summary>
    protected abstract void Process(IOperatorSurface surface);

    /// <inheritdoc />
    protected sealed override void Finish()
    {
        try
        {
            if (_surface is { } surface)
            {
                Finish(surface);
            }
        }
        finally
        {
            Release();
        }
    }

    /// <summary>What <c>EndProcessing</c> does, on the open surface, before
    /// it is released.</summary>
    protected virtual void Finish(IOperatorSurface surface)
    {
    }

    /// <summary>
    /// <c>-Follow</c>: the rows <paramref name="read"/> answers for what
    /// <paramref name="chosen"/> names on <paramref name="surface"/>, now and
    /// again each time the publication advances and the answer changed,
    /// until Ctrl+C — the one follow <c>xmip --follow</c> uses
    /// (<see cref="SurfaceFollow"/>), so a wildcard is matched again at every
    /// notice. Ctrl+C is its normal end.
    /// </summary>
    protected void Following<T>(
        IOperatorSurface surface,
        ScopeSelection chosen,
        Func<IOperatorSurface, ScopeSelection, IReadOnlyList<T>> read)
    {
        Interlocked.Increment(ref _following);
        IAsyncEnumerator<IReadOnlyList<T>> answers = SurfaceFollow
            .Changes(surface, chosen, read, SurfaceFollow.Rows<T>(), PipelineStopToken)
            .GetAsyncEnumerator(PipelineStopToken);

        try
        {
            while (answers.MoveNextAsync().AsTask().GetAwaiter().GetResult())
            {
                foreach (T row in answers.Current)
                {
                    WriteObject(row);
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Ctrl+C: the pipeline is stopping, and the follow with it.
        }
        finally
        {
            answers.DisposeAsync().AsTask().GetAwaiter().GetResult();
            Interlocked.Decrement(ref _following);

            if (PipelineStopToken.IsCancellationRequested)
            {
                Release();
            }
        }
    }

    /// <inheritdoc />
    protected override void StopProcessing()
    {
        // A follow in flight still reads the surface; it releases it as it
        // ends, never under its feet.
        if (Volatile.Read(ref _following) == 0)
        {
            Release();
        }
    }

    /// <summary>The surface, released when PowerShell is done with the
    /// cmdlet, however its pipeline ended.</summary>
    public void Dispose()
    {
        Dispose(disposing: true);

        // The dispose pattern for a type others derive from (CA1816), not a
        // tuning of the collector: nothing here has a finalizer to skip.
        GC.SuppressFinalize(this);
    }

    /// <summary>Releases the surface. A cmdlet holding more overrides it,
    /// releases its own and calls this.</summary>
    /// <param name="disposing">True from <see cref="Dispose()"/>; nothing
    /// here has a finalizer that would pass false.</param>
    protected virtual void Dispose(bool disposing)
    {
        if (disposing)
        {
            Release();
        }
    }

    private void Release()
    {
        (_surface as IDisposable)?.Dispose();
        _surface = null;
    }
}
