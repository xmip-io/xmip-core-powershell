using System.Management.Automation;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>What Tab offers for <c>-Sort</c>: the columns
/// <see cref="SubscriptionQuery"/> orders by, so no word list is kept
/// here.</summary>
public sealed class SubscriptionColumns : IArgumentCompleter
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

        return SubscriptionQuery.Columns
            .Where(column => column.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(column => new CompletionResult(
                column, column, CompletionResultType.ParameterValue, column));
    }
}
