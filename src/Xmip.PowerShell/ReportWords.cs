using System.Collections;
using System.Management.Automation;
using System.Management.Automation.Language;
using Xmip.Operate;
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
        IEnumerable<string> words = [];
        ReportListing? listing = null;

        // A runtime that cannot answer, a remote build or a name that is none
        // leaves no listing: a refusal is said by the command, not by Tab.
        if (RuntimeLibrary.TryGetSection(
            static rules => rules.Reports, RuntimeReports.Entrypoints,
            out RuntimeReports? reports, out _))
        {
            ProgramAudit audit = ModuleAudit.Open();
            _ = parameterName == "Parameter" && fakeBoundParameters?["Name"] is string name
                ? ReportCatalog.TryNamed(reports, audit, name, out listing, out _)
                : ReportCatalog.TryList(reports, audit, out listing, out _);
        }

        if (listing is not null)
        {
            words = parameterName == "Parameter"
                ? listing.Entries
                    .SelectMany(entry => entry.Parameter?.Choices ?? [])
                    .Distinct(StringComparer.Ordinal)
                : listing.Entries.Select(entry => entry.Name);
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
