using System.Collections;
using System.Diagnostics.CodeAnalysis;
using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// How this module audits (ADR-0062): as program <c>Xmip.PowerShell</c>,
/// through the audit capability in the runtime's library
/// (<see cref="ProgramAudit"/>), into the directory <c>powershell.toml</c>
/// names as <c>AuditDirectory</c>, resolved from beside the module — unset,
/// the capability decides: <c>XMIP_AUDIT_DIRECTORY</c>, else the operating
/// system's log. What a cmdlet records is <see cref="XmipCommand"/>'s; what
/// the prompt records is <see cref="PromptMonitor"/>'s. Nothing here writes a
/// record of its own.
/// </summary>
public static class ModuleAudit
{
    /// <summary>The program's name on every record.</summary>
    public const string Program = "Xmip.PowerShell";

    private static bool s_watching;

    /// <summary>The module's audit, as its document says now. The document is
    /// read at each use, so an edit to it is followed without a re-import.</summary>
    public static ProgramAudit Open()
    {
        return new ProgramAudit(
            Program,
            ProgramAudit.Stated(TomlDocument.Read(ModuleSurface.DocumentPath),
                ModuleSurface.Directory));
    }

    /// <summary>Audit what this module leaves unhandled in the session, once
    /// per loaded copy of the module however often it is imported. The audit
    /// and the module's document are both read through the runtime's library,
    /// so it is loaded first: false where none loads, with
    /// <paramref name="refusal"/> naming the library looked for and where,
    /// and nothing read. The import is refused in those words, never as a
    /// failure to read <c>powershell.toml</c> (open problem 621).</summary>
    public static bool TryWatch([NotNullWhen(false)] out string? refusal)
    {
        if (!RuntimeLibrary.TryGetRules(out _, out refusal))
        {
            return false;
        }

        if (!Interlocked.Exchange(ref s_watching, true))
        {
            Open().WatchUnhandled();
        }

        return true;
    }

    /// <summary>What a cmdlet was invoked with, as properties: every bound
    /// parameter and who ran it. None of this module's parameters is a
    /// secret, and the audit capability leaves out any user and password an
    /// address carries, in every record. Each value is said by
    /// <see cref="ProgramAudit.Properties"/>, as the script module's are; only
    /// what is PowerShell's own — a switch, a wrapped object — is unwrapped
    /// here first.</summary>
    public static Dictionary<string, string> Properties(InvocationInfo? invocation)
    {
        Hashtable bound = [with(StringComparer.Ordinal)];

        foreach ((string name, object? value) in invocation?.BoundParameters
            ?? [])
        {
            bound[name] = value switch
            {
                SwitchParameter flag => flag.IsPresent,
                PSObject wrapped => wrapped.BaseObject,
                _ => value,
            };
        }

        Dictionary<string, string> said = ProgramAudit.Properties(bound);
        said["user"] = Environment.UserName;

        return said;
    }

    /// <summary>Record a cmdlet's error as a failure of
    /// <paramref name="action"/>: its exception, and its identifier, category
    /// and target as properties beside <paramref name="properties"/>.</summary>
    public static AuditOutcome? Failed(
        string action, ErrorRecord error, Dictionary<string, string> properties)
    {
        ArgumentNullException.ThrowIfNull(error);
        ArgumentNullException.ThrowIfNull(properties);

        properties["errorId"] = error.FullyQualifiedErrorId ?? string.Empty;
        properties["category"] = error.CategoryInfo.Category.ToString();

        if (error.TargetObject is { } target)
        {
            properties["target"] = target.ToString() ?? string.Empty;
        }

        return Open().Failed(action, error.Exception, properties);
    }
}
