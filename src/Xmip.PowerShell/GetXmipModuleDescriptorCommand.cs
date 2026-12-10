using System.Management.Automation;
using Xmip.Operate;

namespace Xmip.PowerShell;

// One of the three answers that describe the binding; GetXmipAbiCommand.cs
// says why they are cmdlets.

/// <summary>
/// <para type="synopsis">Load a module library and report what it says it
/// is.</para>
/// </summary>
/// <remarks>
/// The first of the seven conformance rules in section 11 of the header: the
/// module exports the entrypoint, accepts the host's abi_version, fills the
/// descriptor, and destroys cleanly. The same probe as <c>xmip probe</c>, and
/// deliberately so: the runtime's one loader opens the library, as a node
/// opens one, and judges it by the rule a node judges it by
/// (<c>xmip_operate.h</c> section 26; ADR-0012, amendment 2026-11-17). The
/// lines the module logged come back with the answer and go to the verbose
/// stream. Whether the module conforms is the probe's own judgment
/// (<see cref="ModuleProbed.Refusal"/>), the one the cli exits on, and so is
/// whether it loaded at all (<see cref="ModuleProbed.Unloadable"/>); the
/// object written is the probe's own answer.
/// </remarks>
/// <example>
/// <code>Get-XmipModuleDescriptor -Library ./module/libxmip_example.so</code>
/// <para>Loads the module's library as a node would, and says what it is and
/// whether it conforms; what the module logged goes to the verbose
/// stream.</para>
/// </example>
[Cmdlet(VerbsCommon.Get, "XmipModuleDescriptor")]
[OutputType(typeof(ModuleProbed))]
public sealed class GetXmipModuleDescriptorCommand : XmipCommand
{
    /// <summary>
    /// <para type="description">Path to the loadable library.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ValueFromPipeline = true)]
    public string[] Library { get; set; } = [];

    // Loaded in Begin, or the pipeline ended there.
    private RuntimeModules? _modules;

    /// <inheritdoc />
    protected override void Begin()
    {
        _modules = Runtime(
            library: null, static rules => rules.Modules, RuntimeModules.Entrypoints);
    }

    /// <inheritdoc />
    protected override void Process()
    {
        if (_modules is not { } modules)
        {
            return;
        }

        foreach (string library in Library)
        {
            string path = GetUnresolvedProviderPathFromPSPath(library);
            ModuleProbed answer = modules.Probe(path);

            if (!answer.Loaded)
            {
                Refuse(new ErrorRecord(
                    new InvalidDataException(answer.Unloadable),
                    "XmipModuleUnloadable",
                    ErrorCategory.InvalidData,
                    path));

                continue;
            }

            foreach (string line in answer.Log)
            {
                WriteVerbose(line);
            }

            WriteObject(answer);
        }
    }
}
