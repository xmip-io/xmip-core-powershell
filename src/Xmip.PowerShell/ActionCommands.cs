using System.Management.Automation;
using Xmip.Operate;
using Xmip.Surface;

namespace Xmip.PowerShell;

/// <summary>
/// <para type="synopsis">Takes an action on the objects piped in, whatever
/// cmdlet found them: the action is their type's.</para>
/// </summary>
/// <remarks>
/// An action belongs to the type of an object; the type implements the trait
/// that declares its actions (ADR-0052, amendment 2026-12-09). A cmdlet that
/// lists — <c>Get-XmipDeadMessage</c>, <c>Get-XmipScope -FailedMessage</c>,
/// <c>Get-XmipInstance -FailedMessage</c>, <c>Get-XmipSubscription</c>,
/// <c>Get-XmipEventSubscription</c> — only finds objects, and none acts: a
/// Message's Replay, a Journey's Resume and Dismiss, a Subscription's Pause
/// and Resume and an Event subscription's Pause, Resume and Remove are each
/// this one cmdlet's <c>-Action</c> on what was piped in. One cmdlet, the
/// action a parameter: a new act on a known noun is a parameter, and here the
/// noun is an object of any type, so every type's actions are this cmdlet's
/// one parameter rather than a switch on each Get- cmdlet or a cmdlet each.
/// <para>Every object is collected first, then grouped by type: each type
/// is previewed — per object whether the action applies and why not, in the
/// runtime's words — and -WhatIf says the preview's sentence while -Confirm
/// asks it, the action's impact High; the objects it applies to are then
/// asked in one call, each node once with every object of its own, each
/// carrying the state it was found in. The node that owns an object checks
/// the role, checks the object is still what it was found as, refuses it
/// where it is not, nothing done, and acts, audited there with who acted.
/// One <see cref="ObjectActed"/> per object comes out, in the order piped
/// in; one refused or greyed is also written as a non-terminating
/// error. A surface that declines every act, a snapshot, is refused once, up
/// front, in its own words — under -WhatIf a warning — and nothing is asked
/// or sent: no confirmation, and no object out for what it would have
/// asked.</para>
/// </remarks>
/// <example>
/// <code>Invoke-XmipAction -Action Pause -WhatIf -Local xmip-&lt;cluster&gt;-&lt;node&gt; `
///     -InputObject (Get-XmipSubscription -Location xmip:///&lt;cluster&gt;/node/&lt;node&gt; `
///         -Local xmip-&lt;cluster&gt;-&lt;node&gt;)</code>
/// <para>Says, for each Subscription the node routes by, whether it would be
/// paused, and why not where it would not, nothing asked.</para>
/// </example>
/// <example>
/// <code>Get-XmipScope -Scope xmip:///&lt;cluster&gt;/node/&lt;node&gt; -FailedMessage `
///     -Local xmip-&lt;cluster&gt;-&lt;node&gt; |
///     Invoke-XmipAction -Action Dismiss -Who alice -Local xmip-&lt;cluster&gt;-&lt;node&gt;</code>
/// <para>Gives up for good every Message that failed at a Send Port of the
/// node, after asking, each audited as alice's.</para>
/// </example>
[Cmdlet(
    VerbsLifecycle.Invoke, "XmipAction",
    SupportsShouldProcess = true,
    ConfirmImpact = ConfirmImpact.High)]
[OutputType(typeof(ObjectActed))]
public sealed class InvokeXmipActionCommand : XmipSurfaceCommand
{
    private readonly List<IActionable> _objects = [];

    /// <summary>
    /// <para type="description">The objects to act on, as a Get- cmdlet
    /// emitted them: a Dead Message Queue entry (a Message), a failed
    /// Message (its Journey), a Subscription, an Event subscription. Of
    /// several types at once, each type is acted on apart.</para>
    /// </summary>
    [Parameter(Mandatory = true, ValueFromPipeline = true)]
    public PSObject[] InputObject { get; set; } = [];

    /// <summary>
    /// <para type="description">The action, by its name, without regard to
    /// case: replay, resume, dismiss, pause, remove — whichever the type of
    /// the objects declares. An action their type does not declare is
    /// refused for those objects, naming the actions it does.</para>
    /// </summary>
    [Parameter(Mandatory = true, Position = 0)]
    [ArgumentCompleter(typeof(ActionWords))]
    public string Action { get; set; } = string.Empty;

    /// <summary>
    /// <para type="description">Who acts, as the node's audit records it. The
    /// current user when omitted.</para>
    /// </summary>
    [Parameter]
    public string? Who { get; set; }

    /// <inheritdoc />
    protected override void Process()
    {
        foreach (PSObject piped in InputObject)
        {
            if (piped?.BaseObject is IActionable one)
            {
                _objects.Add(one);

                continue;
            }

            Refuse(new ErrorRecord(
                new ArgumentException(
                    $"REFUSED: {piped?.BaseObject?.GetType().Name ?? "nothing"} is no object an "
                    + "action belongs to; pipe in what Get-XmipDeadMessage, Get-XmipScope "
                    + "-FailedMessage, Get-XmipInstance -FailedMessage, Get-XmipSubscription or "
                    + "Get-XmipEventSubscription emit."),
                "XmipActionNoObject",
                ErrorCategory.InvalidArgument,
                piped));
        }
    }

    /// <inheritdoc />
    protected override void Finish()
    {
        try
        {
            ObjectActed?[] answered = new ObjectActed?[_objects.Count];
            string declines = Surface.Declines;

            // A surface that declines every act is refused once, up front, in
            // its own words, and nothing is asked or sent — under -WhatIf
            // said as a warning: read from what it says it takes, never its
            // kind (IOperatorSurface.Declines; ADR-0052, amendment
            // 2026-12-09).
            if (_objects.Count > 0 && declines.Length > 0)
            {
                if (WhatIfAsked)
                {
                    WriteWarning(declines);
                }
                else
                {
                    // Its target, every object piped in: none is asked.
                    IActionable[] piped = [.. _objects];
                    Refuse(new ErrorRecord(
                        new InvalidOperationException($"REFUSED: {declines}"),
                        "XmipActionDeclined",
                        ErrorCategory.InvalidOperation,
                        piped));
                }
            }

            foreach (IGrouping<ushort, int> group in Enumerable.Range(0, _objects.Count)
                .GroupBy(at => _objects[at].TypeNumber))
            {
                Each(group.Key, [.. group], answered, declines.Length > 0);
            }

            foreach (ObjectActed? one in answered)
            {
                if (one is not null)
                {
                    WriteObject(one);
                }
            }
        }
        finally
        {
            base.Finish();
        }
    }

    // Whether -WhatIf was asked, bound or as the session's preference.
    private bool WhatIfAsked =>
        MyInvocation.BoundParameters.TryGetValue("WhatIf", out object? bound)
            ? LanguagePrimitives.IsTrue(bound)
            : LanguagePrimitives.IsTrue(SessionState.PSVariable.GetValue("WhatIfPreference"));

    // One type's objects, by their places: refused whole for an action the
    // type does not declare; otherwise previewed, confirmed, and those the
    // action applies to asked in one call — none where the surface declines
    // every act, which was refused once already.
    private void Each(
        ushort number, IReadOnlyList<int> places, ObjectActed?[] answered, bool declined)
    {
        RuntimeActions actions = RuntimeLibrary.Rules.Actions;
        ObjectType? type = actions.Of(number);
        ActionDeclared? action = actions.Named(number, Action);
        string typeName = type?.Name ?? $"type {number}";

        if (type is null || action is null)
        {
            string refused = type is null
                ? $"REFUSED: Xmip declares no type numbered {number}"
                : $"REFUSED: '{Action}' is no action of {type.Called}; its actions are "
                    + string.Join(", ", type.Actions.Select(one => one.Name));

            foreach (int at in places)
            {
                IActionable one = _objects[at];
                answered[at] = Refused(
                    new ObjectActed(one.Node, one.Target, typeName, Action, ActOutcome.Refused,
                        refused),
                    "XmipActionUndeclared");
            }

            return;
        }

        IReadOnlyList<IActionable> objects = [.. places.Select(at => _objects[at])];
        ActionPreview preview = Surface.Preview(action.Id, objects);
        List<int> applying = [];

        for (int at = 0; at < places.Count; at++)
        {
            ObjectPreview seen = preview.Objects[at];

            if (seen.Applies)
            {
                applying.Add(at);
                continue;
            }

            answered[places[at]] = Refused(
                new ObjectActed(seen.Node, seen.Target, typeName, action.Name,
                    ActOutcome.Refused, seen.Said),
                "XmipActionGreyed");
        }

        string caption = $"{action.Name} {typeName}";

        if (applying.Count == 0 || declined
            || !ShouldProcess(preview.Asks, preview.Asks, caption))
        {
            return;
        }

        IReadOnlyList<IActionable> asked = [.. applying.Select(at => objects[at])];

        foreach (IActionable one in asked)
        {
            Acting(Target(typeName, one));
        }

        IReadOnlyList<ObjectActed> acted =
            Surface.Act(action.Id, asked, ScopeOperation.Who(Who), caller: null);

        for (int at = 0; at < acted.Count; at++)
        {
            ObjectActed done = acted[at];
            string target = Target(typeName, asked[at]);

            if (done.Outcome == ActOutcome.Refused)
            {
                answered[places[applying[at]]] = Refused(done, "XmipActionRefused");

                continue;
            }

            if (done.Outcome == ActOutcome.Asked)
            {
                WriteWarning(done.Said);
            }

            Acted(target, done.Said);
            answered[places[applying[at]]] = done;
        }
    }

    // A refusal said as a non-terminating error, and the object kept for the
    // output.
    private ObjectActed Refused(ObjectActed done, string id)
    {
        Refuse(new ErrorRecord(
            new InvalidOperationException(done.Said),
            id,
            ErrorCategory.InvalidOperation,
            done));

        return done;
    }

    private static string Target(string type, IActionable one)
    {
        return $"{type} {one.Target} at {one.Node}";
    }
}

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
        IReadOnlyList<ObjectType> types;

        try
        {
            types = RuntimeLibrary.Rules.Actions.Types;
        }
        catch (InvalidOperationException)
        {
            return [];
        }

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
