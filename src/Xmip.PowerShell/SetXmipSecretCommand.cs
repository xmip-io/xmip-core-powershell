using System.Management.Automation;
using System.Security;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Set the secret a Location presents to the party it
/// connects to, or list the secrets kept.</para>
/// </summary>
/// <remarks>
/// A Location that connects to a party names its proof with
/// <c>secret = "&lt;name&gt;"</c>; the secret itself is never in the TOML. It
/// is kept in the Xmip Administration Database, in a table of its own,
/// its value sealed by Xmip whatever store keeps it, and read as the Location next
/// connects — no restart (ADR-0019, amendment 2026-10-29). Its kinds:
/// password, key (an SSH private key, OpenSSH's form, unencrypted) and
/// certificate (a PEM chain, leaf first, with its private key). One cmdlet
/// for the noun, the act a parameter on it (ADR-0014, amendment
/// 2026-09-15): setting by default, -List to list. The value is held as
/// UTF-8, pinned and overwritten once the act is done, never as a .NET
/// string (<see cref="PinnedSecret"/>); it crosses to the
/// node inside the surface's connection — the local endpoint or Xmip's
/// mutual TLS — and is never read back out: a listing says each secret's
/// name, kind, and when and by whom it was set. Setting, with -WhatIf and
/// -Confirm: <see cref="SecretOperation"/>. Listing:
/// <see cref="SecretRecord"/>.
/// </remarks>
/// <example>
/// <code>Set-XmipSecret -Name party-x -Kind key -Path party-x.key -Local (
///     'xmip-&lt;cluster&gt;-&lt;node&gt;')</code>
/// <para>Keeps the SSH private key in party-x.key as the secret party-x
/// on the node, presented the next time a Location naming it
/// connects.</para>
/// </example>
/// <example>
/// <code>$local = @{ Local = 'xmip-&lt;cluster&gt;-&lt;node&gt;' }
/// Set-XmipSecret -Name party-x -Kind password -Value (Read-Host -AsSecureString) @local</code>
/// <para>Keeps a password typed at the prompt, never shown, as the secret
/// party-x.</para>
/// </example>
/// <example>
/// <code>Set-XmipSecret -List -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Each secret the node keeps: its name, its kind, and when and by
/// whom it was set, never its value.</para>
/// </example>
[Cmdlet(
    VerbsCommon.Set, "XmipSecret",
    DefaultParameterSetName = ValueSet,
    SupportsShouldProcess = true)]
[OutputType(typeof(SecretOperation), ParameterSetName = [ValueSet, PathSet])]
[OutputType(typeof(SecretRecord), ParameterSetName = [ListSet])]
public sealed class SetXmipSecretCommand : XmipSurfaceCommand
{
    private const string ValueSet = "Value";
    private const string PathSet = "Path";
    private const string ListSet = "List";

    /// <summary>
    /// <para type="description">The secret's name, as a Location's secret
    /// names it: letters, digits, '.', '_' and '-'.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0, ParameterSetName = ValueSet)]
    [Parameter(Mandatory = true, Position = 0, ParameterSetName = PathSet)]
    public string Name { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">What it is: password, key or
    /// certificate.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = ValueSet)]
    [Parameter(Mandatory = true, ParameterSetName = PathSet)]
    [ArgumentCompleter(typeof(SecretKinds))]
    public string Kind { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">The value, as a secure string: asked for
    /// without echo where it is not given.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = ValueSet)]
    public SecureString? Value { get; set; }

    /// <summary>
    /// <para type="description">A file holding the value — a key's or a
    /// certificate's PEM — read once and not kept.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = PathSet)]
    public string? Path { get; set; }

    /// <summary>
    /// <para type="description">List the secrets kept, never a
    /// value.</para>
    /// </summary>
    [Parameter(Mandatory = true, ParameterSetName = ListSet)]
    public SwitchParameter List { get; set; }

    /// <summary>
    /// <para type="description">The node it is set through, such as
    /// xmip:///&lt;cluster&gt;/node/&lt;node&gt;. Omitted, the one node the
    /// surface reaches.</para>
    /// </summary>
    [Parameter]
    [Alias("Node")]
    public string? Location { get; set; }

    /// <summary>
    /// <para type="description">Who acts, as the node's audit records it. The
    /// current user when omitted.</para>
    /// </summary>
    [Parameter(ParameterSetName = ValueSet)]
    [Parameter(ParameterSetName = PathSet)]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override void Process(IOperatorSurface surface)
    {
        string node = Location ?? string.Empty;

        if (ParameterSetName == ListSet)
        {
            Listed(surface, node);
            return;
        }

        string target = $"the secret '{Name}'";

        if (!ShouldProcess(target, SecretOperation.Act))
        {
            return;
        }

        using PinnedSecret? secret = Read();

        if (secret is null)
        {
            return;
        }

        Acting(target);
        SecretOperation done = surface.SetSecret(
            node, Name, Kind, secret.Utf8, ScopeOperation.Who(Who), caller: null);

        if (done.Outcome == Abi.Operate.Acted.Uncertain)
        {
            Doubt(target, done.Result, target);
            WriteObject(done);

            return;
        }

        if (!done.Applied)
        {
            Refuse(new ErrorRecord(
                new InvalidOperationException(done.Result),
                "XmipSecretRefused",
                ErrorCategory.InvalidOperation,
                target));

            return;
        }

        Acted(target, done.Result);
        WriteObject(done);
    }

    private void Listed(IOperatorSurface surface, string node)
    {
        // A node that refuses or does not answer is an answer: tested, never
        // caught.
        if (!surface.TrySecrets(
            node, caller: null, out IReadOnlyList<SecretRecord>? secrets, out string? refusal))
        {
            Refuse(new ErrorRecord(
                new InvalidOperationException(refusal),
                "XmipSecretsUnlisted",
                ErrorCategory.ResourceUnavailable,
                node));

            return;
        }

        foreach (SecretRecord secret in secrets)
        {
            WriteObject(secret);
        }
    }

    // The value pinned as UTF-8, from the secure string or the file's bytes
    // as they lie; null where the file could not be read, said as an error.
    private PinnedSecret? Read()
    {
        if (Value is not null)
        {
            return PinnedSecret.From(Value);
        }

        try
        {
            return PinnedSecret.Read(GetUnresolvedProviderPathFromPSPath(Path));
        }
        catch (IOException failed)
        {
            // No .NET call opens a file without throwing where it cannot:
            // the one catch, said as the cmdlet's error.
            Refuse(new ErrorRecord(failed, "XmipSecretUnread", ErrorCategory.ReadError, Path));

            return null;
        }
    }
}
