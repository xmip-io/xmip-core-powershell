using System.Management.Automation;
using Xmip.Operate;

namespace Xmip.PowerShell;

/// <summary>
/// What <c>New-XmipCertificate</c> and <c>Get-XmipCertificate</c> share: the
/// runtime's certificate exports, loaded once a call (<c>xmip_operate.h</c>
/// sections 19, 22 and 23), and one act — asked with -WhatIf and -Confirm,
/// audited as it begins and as it ends, its record written where it was
/// done and its refusal in the runtime's words where it was not.
/// </summary>
public abstract class CertificateCommand : XmipCommand
{
    /// <summary>
    /// <para type="description">The runtime's native library to ask.
    /// Omitted, it is found by the one rule: XMIP_RUNTIME_LIBRARY, else beside
    /// the module.</para>
    /// </summary>
    [Parameter]
    public string? Library { get; set; }

    // Loaded in Begin, or the pipeline ended there.
    private RuntimeCertificates? _certificates;

    /// <inheritdoc />
    protected override void Begin()
    {
        _certificates = Runtime(Library).Certificates;
    }

    /// <inheritdoc />
    protected sealed override void Process()
    {
        if (_certificates is { } certificates)
        {
            Process(certificates);
        }
    }

    /// <summary>What <c>ProcessRecord</c> does, with the runtime's
    /// certificate exports.</summary>
    protected abstract void Process(RuntimeCertificates certificates);

    /// <summary>
    /// The act <paramref name="action"/> on <paramref name="target"/>, where
    /// the person agrees: audited as it begins, <paramref name="act"/> asked,
    /// its record written and audited as it ends where it was done, its
    /// refusal written where it was not.
    /// </summary>
    protected void Act(
        string target, string action,
        Func<(bool Ok, string Refused, object Answer, string Result)> act)
    {
        ArgumentNullException.ThrowIfNull(act);

        if (!ShouldProcess(target, action))
        {
            return;
        }

        Acting(target);

        // A refusal, the remote build's among them, is an answer in words.
        (bool ok, string refused, object answer, string result) = act();
        Answer(ok, refused, answer, target);

        if (ok)
        {
            Acted(target, result);
        }
    }

    /// <summary>The record where it was done; the refusal in words where
    /// not.</summary>
    protected void Answer(bool ok, string refused, object answer, string target)
    {
        if (ok)
        {
            WriteObject(answer);
            return;
        }

        Refuse(new ErrorRecord(
            new InvalidOperationException(refused),
            "XmipCertificateRefused",
            ErrorCategory.InvalidOperation,
            target));
    }
}
