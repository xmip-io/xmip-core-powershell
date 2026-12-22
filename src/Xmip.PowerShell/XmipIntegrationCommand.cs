using System.Management.Automation;
using System.Text;
using System.Text.Json.Nodes;
using Xmip.Operate;

namespace Xmip.PowerShell;

/// <summary>Stage a new document without changing the environment.</summary>
public abstract class XmipIntegrationCommand : XmipCommand
{
    /// <summary>Source or target cluster configuration.</summary>
    [Parameter(Mandatory = true, Position = 0)]
    [ValidateNotNullOrWhiteSpace]
    public string Path { get; set; } = string.Empty;

    /// <summary>New output file, never an existing file.</summary>
    [Parameter(Mandatory = true, Position = 2)]
    [ValidateNotNullOrWhiteSpace]
    public string OutFile { get; set; } = string.Empty;

    /// <summary>Path to the native Xmip Operations library.</summary>
    [Parameter]
    public string? Library { get; set; }

    /// <summary>Documents to pass to the native package implementation.</summary>
    protected abstract JsonObject Request();

    /// <summary>Resolve paths in the caller's PowerShell location.</summary>
    protected string ReadDocument(string path)
    {
        return File.ReadAllText(GetUnresolvedProviderPathFromPSPath(path));
    }

    /// <inheritdoc />
    protected override void Process()
    {
        string output = GetUnresolvedProviderPathFromPSPath(OutFile);
        if (!ShouldProcess(output, AuditAction))
        {
            return;
        }

        Acting(output);
        RuntimeIntegration packages = Runtime(
            Library, rules => rules.Integration, RuntimeIntegration.Entrypoints);
        if (!packages.TryTransfer(ReadDocument(Path), Request(), out string? text, out string? why))
        {
            Stop(new ErrorRecord(new InvalidDataException(why), "XmipIntegrationConflict",
                ErrorCategory.InvalidData, Path));
        }

        using (FileStream stream = new(
            output, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            using StreamWriter writer = new(stream, new UTF8Encoding(false));
            writer.Write(text);
        }

        Acted(output, "Created");
        WriteObject(new FileInfo(output));
    }
}
