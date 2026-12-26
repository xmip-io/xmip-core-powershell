using System.Diagnostics;
using System.Diagnostics.CodeAnalysis;
using System.Management.Automation;
using Xmip.Abi.Operate;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// What every cmdlet in this module shares: its audit (ADR-0062). Every
/// error a cmdlet writes (<see cref="Refuse"/>) or ends on
/// (<see cref="Stop"/>), and every exception that leaves it, is recorded as a
/// failure of the cmdlet — the action its name, the bound parameters its
/// properties — before PowerShell shows it; an act that changes the estate
/// records its beginning and end (<see cref="Acting"/>, <see cref="Acted"/>).
/// A cmdlet writes its steps in <see cref="Begin"/>, <see cref="Process"/>
/// and <see cref="Finish"/>, which is what lets the audit be written here once.
/// </summary>
public abstract class XmipCommand : PSCmdlet
{
    // Set when a failure was recorded on its way out, so the exception
    // PowerShell raises for it is not recorded a second time.
    private bool _recorded;

    /// <summary>The action this cmdlet's records carry: its name.</summary>
    protected string AuditAction => MyInvocation?.MyCommand?.Name ?? GetType().Name;

    /// <inheritdoc />
    protected sealed override void BeginProcessing()
    {
        Audited(Begin);
    }

    /// <inheritdoc />
    protected sealed override void ProcessRecord()
    {
        Audited(Process);
    }

    /// <inheritdoc />
    protected sealed override void EndProcessing()
    {
        Audited(Finish);
    }

    /// <summary>What <c>BeginProcessing</c> does.</summary>
    protected virtual void Begin()
    {
    }

    /// <summary>What <c>ProcessRecord</c> does.</summary>
    protected virtual void Process()
    {
    }

    /// <summary>What <c>EndProcessing</c> does.</summary>
    protected virtual void Finish()
    {
    }

    /// <summary>A non-terminating error: recorded, then written.</summary>
    protected void Refuse(ErrorRecord error)
    {
        ModuleAudit.Failed(AuditAction, error, ModuleAudit.Properties(MyInvocation));
        WriteError(error);
    }

    /// <summary>An act on <paramref name="target"/> that may have been done,
    /// the node lost before it answered: recorded as uncertain, neither
    /// finished nor a failure, then written as a non-terminating error, so a
    /// script that stops on errors stops before it repeats the act.</summary>
    protected void Doubt(string target, string said, object about)
    {
        Dictionary<string, string> properties = ModuleAudit.Properties(MyInvocation);
        properties["target"] = target;
        properties["outcome"] = Abi.Operate.Acted.Uncertain.Word();
        ModuleAudit.Open().Record(
            AuditAction, AuditPhase.Execute, AuditSeverity.Warning, said, properties);
        WriteError(new ErrorRecord(
            new InvalidOperationException(said),
            "XmipActUncertain",
            ErrorCategory.OperationStopped,
            about));
    }

    /// <summary>A terminating error: recorded, then thrown.</summary>
    [DoesNotReturn]
    protected void Stop(ErrorRecord error)
    {
        ModuleAudit.Failed(AuditAction, error, ModuleAudit.Properties(MyInvocation));
        _recorded = true;
        ThrowTerminatingError(error);

        throw new UnreachableException("ThrowTerminatingError returned.");
    }

    /// <summary>
    /// A path as PowerShell reads one, from the current location and through
    /// its providers; a blank one is no path, and stays nothing.
    /// </summary>
    protected string? Resolved(string? path)
    {
        return string.IsNullOrWhiteSpace(path) ? null : GetUnresolvedProviderPathFromPSPath(path);
    }

    /// <summary>
    /// The runtime's rules, loaded once a call from the library
    /// <paramref name="library"/> names, else by the one rule:
    /// <c>XMIP_RUNTIME_LIBRARY</c>, else beside the module. Where none loads,
    /// the pipeline ends on the error, recorded.
    /// </summary>
    protected RuntimeRules Runtime(string? library)
    {
        _ = ModuleSurface.Runtime(Resolved(library));

        // No library loaded is an answer, tested; the error says where it
        // looked and how to put one there.
        if (!RuntimeLibrary.TryGetRules(out RuntimeRules? rules, out string? refusal))
        {
            Stop(new ErrorRecord(
                new InvalidOperationException(refusal),
                "XmipRuntimeUnloadable",
                ErrorCategory.ResourceUnavailable,
                library));
        }

        return rules;
    }

    /// <summary>
    /// The section <paramref name="section"/> reads of the runtime's rules,
    /// loaded as <see cref="Runtime(string?)"/> loads them. Where the library
    /// is the runtime's remote build, which does not export the section's
    /// <paramref name="entrypoints"/>, the pipeline ends on why, recorded.
    /// </summary>
    protected T Runtime<T>(
        string? library, Func<RuntimeRules, T?> section, IReadOnlyList<string> entrypoints)
        where T : class
    {
        ArgumentNullException.ThrowIfNull(section);

        RuntimeRules rules = Runtime(library);
        T? found = section(rules);

        if (found is null)
        {
            Stop(new ErrorRecord(
                new InvalidOperationException(rules.Refusal(entrypoints)),
                "XmipRuntimeSectionMissing",
                ErrorCategory.NotImplemented,
                library));
        }

        return found;
    }

    /// <summary>Record that an act on <paramref name="target"/> begins.</summary>
    protected void Acting(string target)
    {
        Dictionary<string, string> said = ModuleAudit.Properties(MyInvocation);
        said["target"] = target;
        ModuleAudit.Open().Record(
            AuditAction, AuditPhase.Begin, AuditSeverity.Information, properties: said);
    }

    /// <summary>Record that the act on <paramref name="target"/> finished,
    /// saying <paramref name="result"/>. An act that did not is a
    /// <see cref="Refuse"/>.</summary>
    protected void Acted(string target, string result)
    {
        Dictionary<string, string> said = ModuleAudit.Properties(MyInvocation);
        said["target"] = target;
        ModuleAudit.Open().Record(
            AuditAction, AuditPhase.Finished, AuditSeverity.Information, result, said);
    }

    /// <summary>
    /// Write one record an operator opened by naming it: the record itself,
    /// shown first as its type's name with <c>#Opened</c> after it, so the
    /// list view of that name in Xmip.PowerShell.Format.ps1xml is its
    /// default, where a listing of the same type is a table. A view chosen
    /// by a type name, never by the order the views are declared in, which
    /// PowerShell takes the first of.
    /// </summary>
    protected void WriteOpened(object record)
    {
        ArgumentNullException.ThrowIfNull(record);

        PSObject opened = PSObject.AsPSObject(record);
        opened.TypeNames.Insert(0, $"{record.GetType().FullName}#Opened");
        WriteObject(opened);
    }

    // The exception leaves untouched: the filter records it and declines,
    // so PowerShell reports it exactly as it would have.
    private void Audited(Action step)
    {
        try
        {
            step();
        }
        catch (Exception failure) when (Unrecorded(failure))
        {
            throw;
        }
    }

    private bool Unrecorded(Exception failure)
    {
        if (!_recorded && failure is not PipelineStoppedException)
        {
            _recorded = true;
            ModuleAudit.Open().Failed(
                AuditAction, failure, ModuleAudit.Properties(MyInvocation));
        }

        return false;
    }
}
