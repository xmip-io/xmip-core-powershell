using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>What Tab offers for <c>-Kind</c>: the kinds a secret is, as
/// <see cref="SecretRecord.Kinds"/> says them, so no word list is kept
/// here.</summary>
public sealed class SecretKinds : IArgumentCompleter
{
    /// <inheritdoc />
    public IEnumerable<CompletionResult> CompleteArgument(
        string commandName,
        string parameterName,
        string wordToComplete,
        System.Management.Automation.Language.CommandAst commandAst,
        System.Collections.IDictionary fakeBoundParameters)
    {
        string typed = (wordToComplete ?? string.Empty).Trim('\'', '"');

        return SecretRecord.Kinds
            .Where(kind => kind.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(kind => new CompletionResult(
                kind, kind, CompletionResultType.ParameterValue, kind));
    }
}
