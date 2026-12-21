using System.Collections;
using System.Management.Automation;
using System.Management.Automation.Language;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// What Tab offers for <c>-Severity</c>, <c>-Sort</c> and <c>-Action</c>: the
/// words the audit capability answers with — its severities, its columns, and
/// the actions recorded where the module's audit is — so no word list is kept
/// here. Nothing when the audit cannot be read.
/// </summary>
public sealed class AuditWords : IArgumentCompleter
{
    /// <inheritdoc />
    public IEnumerable<CompletionResult> CompleteArgument(
        string commandName,
        string parameterName,
        string wordToComplete,
        CommandAst commandAst,
        IDictionary fakeBoundParameters)
    {
        IReadOnlyList<string> words = [];

        try
        {
            if (ModuleAudit.Open().TryRead(
                new AuditQuery { Limit = 1 }, out AuditRead? read, out _))
            {
                words = parameterName switch
                {
                    "Category" => read.Categories,
                    "Severity" => read.Severities,
                    "Sort" => read.Columns,
                    _ => read.Actions,
                };
            }
        }
        catch (Exception unread) when (unread is IOException or InvalidOperationException)
        {
            // The file there and unreadable, or no runtime library to read it
            // with: Tab offers nothing, and the command itself says why.
            words = [];
        }

        string typed = (wordToComplete ?? string.Empty).Trim('\'', '"');

        return words
            .Where(word => word.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(word => new CompletionResult(
                word.Contains(' ', StringComparison.Ordinal) ? $"'{word}'" : word,
                word,
                CompletionResultType.ParameterValue,
                word));
    }
}
