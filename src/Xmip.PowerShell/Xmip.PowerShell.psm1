# Xmip's prompt integration. The binary nested module owns cmdlets and the
# background observer; this script only composes its cached segment with the
# prompt that was already installed.

# Everything this script defines runs under these, the prompt and its removal
# among it: strict mode 3.0, since Latest is not deterministic, and 'Stop'
# (powershell-style.md 5a). Neither was set until 2026-12-09.
Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

# Whatever prompt is in force, wherever it lives: posh-git exports its prompt
# from its module rather than defining a global one, so a lookup of
# Function:\global:prompt found nothing and this module fell back to a bare
# "PS >", losing the git segment (the owner, 2026-09-15). A script block keeps
# the session state it was written in, so posh-git's still renders as its own.
# No prompt at all is an answer, tested rather than caught.
$script:PreviousPrompt = (Test-Path -Path Function:\prompt) ?
(Get-Item -Path Function:\prompt).ScriptBlock : $null
$script:PreviousPrompt ??= { "PS $($executionContext.SessionState.Path.CurrentLocation)> " }

# Whatever this module leaves unhandled in the session is audited before the
# session sees it (ADR-0062); the cmdlets and the prompt record their own
# failures through the same audit. Both are the runtime's, so a module with
# no runtime library is refused here, in words that say which library was
# looked for and where, before anything is read (open problem 621).
[string] $refusal = $null

if (-not [Xmip.PowerShell.ModuleAudit]::TryWatch([ref] $refusal)) {
    throw $refusal
}

[Xmip.PowerShell.PromptMonitor]::Start()

# Where posh-git puts a repository's state: after the path and before the
# closing ">", "D:\Repos\Xmip [main] [R:12 P:11 S:10]> ". The owner asked
# for the same kind of output as posh-git and the segment stood in front of
# the whole prompt until 2026-09-18. The prompt in force is rendered first;
# ours goes in before its trailing ">" and whatever escape codes close it. A
# prompt that ends some other way keeps ours in front, as before. Colored
# with escape codes, because a returned string is what a prompt composes.
$script:XmipPrompt = {
    [Xmip.PowerShell.XmipPromptPart[]] $parts = [Xmip.PowerShell.PromptMonitor]::Current.Parts

    # Nothing to say is nothing on the line, as posh-git outside a repository.
    if ($parts.Count -eq 0) {
        return & $script:PreviousPrompt
    }

    # Joined once, never grown a part at a time (powershell-style.md 5a).
    [string] $text = -join @(
        foreach ($part in $parts) {
            $PSStyle.Foreground.FromConsoleColor($part.Color) + $part.Text
        }
        $PSStyle.Reset
    )
    [string] $previous = -join @(& $script:PreviousPrompt)

    if ($previous -match '(?s)^(?<before>.*?)(?<close>\s*>+\s*(?:\e\[[0-9;]*m)*)$') {
        return $Matches['before'] + ' ' + $text + $Matches['close']
    }

    $text + ' ' + $previous
}

Set-Item -Path Function:\global:prompt -Value $script:XmipPrompt

$ExecutionContext.SessionState.Module.OnRemove = {
    [Xmip.PowerShell.PromptMonitor]::Stop()

    $current = (Test-Path -Path Function:\global:prompt) ?
    (Get-Item -Path Function:\global:prompt) : $null

    # A function set from a script block keeps that block's module. Ours was
    # this module's, and the shell has already dropped it by the time this
    # runs, so nothing is in force; the previous one is its own provider's
    # again — posh-git's, say — and outlives this removal. Another provider
    # that took the prompt over in the meantime keeps it, one of no module,
    # a profile's, among them.
    if ($null -eq $current -or ${current}?.Module?.Name -eq 'Xmip.PowerShell') {
        Set-Item -Path Function:\global:prompt -Value $script:PreviousPrompt
    }
}
