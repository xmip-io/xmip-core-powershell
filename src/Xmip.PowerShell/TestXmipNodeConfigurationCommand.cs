using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Whether a node configuration file would start, judged
/// by the runtime that would start it.</para>
/// </summary>
/// <remarks>
/// The file's text crosses, not its path: the runtime validates a proposed
/// document and publishes nothing (ADR-0027 clause 9). Test, because that is
/// what it does — a document goes in, a verdict comes out, and nothing is
/// applied. The verdict is the <see cref="ConfigurationVerdict"/>
/// <c>xmip validate</c> renders and the desktop decides from.
/// </remarks>
/// <example>
/// <code>Test-XmipNodeConfiguration -Path ./node.xmip</code>
/// <para>Whether node.xmip would start, and what the runtime refuses in it
/// where it would not; nothing is started.</para>
/// </example>
[Cmdlet(VerbsDiagnostic.Test, "XmipNodeConfiguration")]
[OutputType(typeof(ConfigurationVerdict))]
public sealed class TestXmipNodeConfigurationCommand : XmipCommand, IDisposable
{
    private ConfigurationRuntime? _runtime;

    /// <summary>
    /// <para type="description">Path to the node configuration TOML.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
    public string[] Path { get; set; } = [];

    /// <summary>
    /// <para type="description">The runtime's native library to ask, the one
    /// exporting xmip_validate_v1. Omitted, it is found by the one rule:
    /// XMIP_RUNTIME_LIBRARY, else beside the module.</para>
    /// </summary>
    [Parameter]
    public string? Library { get; set; }

    /// <inheritdoc />
    protected override void Begin()
    {
        _runtime = new ConfigurationRuntime(ModuleSurface.Runtime(Resolved(Library)));

        if (!_runtime.IsLoaded)
        {
            // A runtime that cannot be loaded is a terminating condition:
            // there is no next document it could judge.
            Stop(new ErrorRecord(
                new InvalidOperationException(_runtime.Reason),
                "XmipRuntimeUnloadable",
                ErrorCategory.ResourceUnavailable,
                _runtime.Path));
        }
    }

    /// <inheritdoc />
    protected override void Process()
    {
        // Loaded in Begin, or the pipeline ended there.
        if (_runtime is not { } runtime)
        {
            return;
        }

        foreach (string configuration in Path)
        {
            string path = GetUnresolvedProviderPathFromPSPath(configuration);
            ConfigurationVerdict verdict = runtime.Validate(path);

            if (!File.Exists(path))
            {
                Refuse(new ErrorRecord(
                    new FileNotFoundException(verdict.Said, path),
                    "XmipNodeConfigurationMissing",
                    ErrorCategory.ObjectNotFound,
                    path));

                continue;
            }

            WriteObject(verdict);
        }
    }

    /// <inheritdoc />
    protected override void Finish()
    {
        _runtime?.Dispose();
    }

    /// <inheritdoc />
    protected override void StopProcessing()
    {
        _runtime?.Dispose();
    }

    /// <summary>The runtime, released when PowerShell is done with the
    /// cmdlet, however its pipeline ended.</summary>
    public void Dispose()
    {
        _runtime?.Dispose();
    }
}
