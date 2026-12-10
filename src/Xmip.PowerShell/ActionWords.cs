using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>What Tab offers for <c>-Action</c>: every action a type Xmip
/// declares, by its name, read from the runtime, so no word list is kept
/// here.</summary>
public sealed class ActionWords : IArgumentCompleter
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

        // No runtime library loaded is an answer: Tab offers nothing.
        if (!RuntimeLibrary.TryGetRules(out RuntimeRules? rules, out _))
        {
            return [];
        }

        IReadOnlyList<ObjectType> types = rules.Actions.Types;

        return types
            .SelectMany(type => type.Actions.Select(action => (type, action)))
            .GroupBy(pair => pair.action.Word, StringComparer.Ordinal)
            .Where(words => words.Key.StartsWith(typed, StringComparison.OrdinalIgnoreCase))
            .Select(words => new CompletionResult(
                words.Key,
                words.Key,
                CompletionResultType.ParameterValue,
                string.Join(
                    "; ",
                    words.Select(pair => $"{pair.type.Name}: {pair.action.Says}"))));
    }
}
