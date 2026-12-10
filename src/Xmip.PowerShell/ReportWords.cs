using System.Collections;
using System.Management.Automation;
using System.Management.Automation.Language;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// What Tab offers for <c>-Name</c> and <c>-Parameter</c>: the names the
/// runtime lists, and the choices of the Report <c>-Name</c> names — each
/// Report's where none is named — so no word list is kept here. Nothing when
/// the runtime cannot answer.
/// </summary>
public sealed class ReportWords : IArgumentCompleter
{
    /// <inheritdoc />
    public IEnumerable<CompletionResult> CompleteArgument(
        string commandName,
        string parameterName,
        string wordToComplete,
        CommandAst commandAst,
        IDictionary fakeBoundParameters)
    {
        IEnumerable<string> words;

        try
        {
            object? named = fakeBoundParameters?["Name"];
            ReportListing listing = parameterName == "Parameter" && named is string name
                ? ReportCatalog.Named(ModuleAudit.Open(), name)
                : ReportCatalog.List(ModuleAudit.Open());

            words = parameterName == "Parameter"
                ? listing.Entries
                    .SelectMany(entry => entry.Parameter?.Choices ?? [])
                    .Distinct(StringComparer.Ordinal)
                : listing.Entries.Select(entry => entry.Name);
        }
        catch (InvalidOperationException)
        {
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
