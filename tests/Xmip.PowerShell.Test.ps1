#requires -PSEdition Core
#requires -Version 7.7.1

<#
    The operator module had no tests, and ARCHITECTURE.md said it did.

    What is checked here is the PowerShell shape and nothing else: the
    cmdlets answer, by name, by manifest agreement, and by the objects they
    emit. Objects rather than text is the whole reason this surface exists
    (ADR-0014), so the tests assert on properties and never on rendering.

    The binding's agreement with the normative header is not tested here.
    It was, until 2026-09-14: this file parsed `include/xmip_module.h` and
    compared it with what the assembly exposed. Since ADR-0014's amendment of
    2026-09-09 the binding is one project in xmip-core-abi, and
    `Xmip.Abi.Test` (Header.cs, XmipStatusTest.cs) compares that one
    binding with the header. A second copy of the comparison here tested the
    same assembly against the same header, and would have drifted from the
    first — which is the failure a shared binding exists to prevent.

    ## Why this builds into a temporary directory

    A loaded binary module locks its own assembly. On 2026-09-03 a `dotnet
    build` in this repository failed ten retries because a pwsh session started
    the day before still held `bin/Debug/net11.0/Xmip.PowerShell.dll` — and the
    session belonged to the operator, not to the build.

    Running the tests out of `bin/` would make that worse: every test run would
    lock the file the next build has to write. So the suite builds a fresh copy
    into a per-run temporary directory and imports that. The repository's own
    output is never loaded and never locked, and `dotnet build` keeps working
    while a test session is open.

    The temporary copy is left behind on purpose. It is locked by the session
    that imported it, deleting it would fail, and a failed cleanup at the end of
    a green run reads as a broken suite.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute(
    'PSAvoidUsingConvertToSecureStringWithPlainText', '',
    Justification = 'The secret test draws a random GUID as test data, never a real secret.')]
param()

BeforeAll {
    # The estate's test helpers. It sets $script:Root to the estate's root, so
    # it is read first and the module's own root set after.
    . (Join-Path -Path $PSScriptRoot -ChildPath '../../../../../test/Initialize-XmipTest.ps1')

    [string] $script:Root = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..')).Path
    # The operator surface's fixtures, which these tests read as a node publishes them.
    [string] $script:Fixtures =
    Join-Path -Path $script:Root -ChildPath '../operate/dotnet/Xmip.Surface.Test/Fixture'

    # Every failure a test provokes is audited (ADR-0062), into this run's own
    # drive and never the operating system's log or .local-work/audit.
    $script:AuditBefore = $env:XMIP_AUDIT_DIRECTORY
    $env:XMIP_AUDIT_DIRECTORY = Join-Path -Path $TestDrive -ChildPath 'audit'

    $script:Project =
    Join-Path -Path $script:Root -ChildPath 'src/Xmip.PowerShell/Xmip.PowerShell.csproj'
    $script:Manifest =
    Join-Path -Path $script:Root -ChildPath 'src/Xmip.PowerShell/Xmip.PowerShell.psd1'

    # Its own folder, never removed in the run: the module loaded from it
    # holds its assembly open.
    $script:Output = (New-TemporaryDirectory).FullName

    # Built as the estate runs every dotnet, so no build server outlives it
    # (Invoke-XmipTool; ADR-0053, amendment 2026-12-06, clause 13).
    [pscustomobject] $built = & (Get-Module -Name Xmip) {
        param($Project, $Output)
        Invoke-XmipTool -Tool dotnet -Output None -Argument @(
            'build', $Project, '--output', $Output, '--verbosity', 'quiet', '--nologo')
    } $script:Project $script:Output

    if (-not $built.Passed) {
        throw [System.InvalidOperationException]::new(
            "Building $script:Project failed. Nothing below can mean anything.")
    }

    Copy-Item -LiteralPath $script:Manifest -Destination $script:Output -Force

    # A prompt provider that exports its prompt from a module, as posh-git
    # does, in force before the module is imported. Splatted: Invoke-Formatter
    # 1.24.0 flips the case of a -ScriptBlock written here on every pass.
    [hashtable] $provider = @{
        Name        = 'FakePromptProvider'
        ScriptBlock = { function prompt { 'provider> ' } }
    }
    New-Module @provider | Import-Module -Global

    Import-Module -Name (Join-Path -Path $script:Output -ChildPath 'Xmip.PowerShell.psd1') -Force

    # The test cluster's names, from the estate's one reader (ADR-0056,
    # amendment 2026-10-03): configure, through this very operator module,
    # which is why it is read after the import — a process loads one
    # Xmip.PowerShell, and the estate's module takes the one loaded
    # (Import-XmipOperatorModule; ADR-0031, amendment 2026-11-17).
    $script:Cluster = Get-XmipTestCluster
    # A node is found by what it declares, the first in the names' order.
    [string] $script:Receiver = @($script:Cluster.Nodes |
            Where-Object { $script:Cluster.Role[$_] -split '[,+]' -contains 'receiving' })[0]
    [string] $script:Sender = @($script:Cluster.Nodes |
            Where-Object { $script:Cluster.Role[$_] -split '[,+]' -contains 'sending' })[0]
    # Each node's scope, by its place in the names' order.
    [string[]] $script:At = @($script:Cluster.Nodes |
            ForEach-Object { "$($script:Cluster.Scope)/node/$_" })
    # Two node names run together: no scope is named so.
    [string] $script:Nowhere = "xmip:///$($script:Cluster.Nodes[0])$($script:Cluster.Nodes[1])"

    $script:Module = Get-Module -Name Xmip.PowerShell
    $script:Declared = Import-PowerShellDataFile -Path $script:Manifest
}

AfterAll {
    $env:XMIP_AUDIT_DIRECTORY = $script:AuditBefore
    Remove-Module -Name Xmip.PowerShell -Force -ErrorAction Ignore
    Remove-Module -Name FakePromptProvider -Force -ErrorAction Ignore
}

Describe 'The module loads and exports what it says' {
    It 'exports every cmdlet the manifest names' {
        foreach ($name in $script:Declared.CmdletsToExport) {
            $script:Module.ExportedCmdlets.Keys |
                Should-ContainCollection $name -Because "$name is in CmdletsToExport"
        }
    }

    It 'names every cmdlet it exports in the manifest' {
        # The other direction. A cmdlet the manifest does not list works when
        # the module is imported by path and vanishes when it is imported by
        # name from PSModulePath — the same defect the estate module had.
        foreach ($name in $script:Module.ExportedCmdlets.Keys) {
            $script:Declared.CmdletsToExport |
                Should-ContainCollection $name -Because "$name is exported and unlisted"
        }
    }

    It 'uses an approved verb for every cmdlet' {
        [string[]] $approved = @((Get-Verb).Verb)

        foreach ($name in $script:Module.ExportedCmdlets.Keys) {
            $approved | Should-ContainCollection ($name -split '-')[0] -Because "$name"
        }
    }

    It 'gives every cmdlet help: a synopsis, a description, its parameters and an example' {
        # The build writes it from the cmdlets' doc comments, beside the
        # assembly (build/New-CmdletHelp.ps1). Until 2026-12-09 there was
        # none, and Get-Help said each cmdlet's syntax and 'REMARKS None'.
        Test-Path -LiteralPath (Join-Path -Path $script:Output -ChildPath 'Xmip.PowerShell.dll-Help.xml') |
            Should-BeTrue

        foreach ($name in $script:Module.ExportedCmdlets.Keys) {
            $help = Get-Help -Name $name -Full

            # Where no help is found, the synopsis is the syntax line.
            [string] $synopsis = $help.Synopsis
            $synopsis | Should-NotBeEmptyString -Because $name
            $synopsis | Should-NotBeLikeString "$name *" -Because "$name has a synopsis"
            ($help.description | Out-String).Trim() | Should-NotBeEmptyString -Because $name
            @($help.examples.example).Count | Should-BeGreaterThan 0 -Because $name
            # It begins the example or a stage of its pipeline: Invoke-XmipAction
            # acts on what a Get- cmdlet found and piped to it.
            [string] $runs = "(^|\|)\s*$([regex]::Escape($name))\b"
            [string] $code = @($help.examples.example)[0].code
            $code | Should-MatchString -CaseSensitive $runs -Because "$name's first example runs it"

            # A cmdlet that takes none, Get-XmipAbi, has no parameter list.
            $listed = $help.parameters.PSObject.Properties['parameter']
            foreach ($parameter in @(if ($listed) { $listed.Value })) {
                ($parameter.description | Out-String).Trim() |
                    Should-NotBeEmptyString -Because "$name -$($parameter.name)"
            }
        }
    }

    It 'has a table view for every object a cmdlet hands the operator' {
        # ADR-0014: every operator object is typed and has a table view. An
        # object with more than four properties and none is a vertical list.
        $script:Declared.FormatsToProcess | Should-ContainCollection 'Xmip.PowerShell.Format.ps1xml'

        foreach ($cmdlet in $script:Module.ExportedCmdlets.Values) {
            foreach ($type in @($cmdlet.OutputType.Type)) {
                Get-FormatData -TypeName $type.FullName |
                    Should-NotBeNull -Because "$($cmdlet.Name) writes $($type.FullName)"
            }
        }
    }

    It 'requires the PowerShell floor ADR-0021 states' {
        # 7.7.1 Core. A binary module that loads on an older host is a module
        # that will fail somewhere less obvious than the import.
        $script:Declared.PowerShellVersion | Should-Be '7.7.1'
        $script:Declared.CompatiblePSEditions | Should-ContainCollection 'Core'
    }

    It 'refuses the import where no runtime library loads, naming the one looked for' {
        # Open problem 621, 2026-12-09: with none, the import failed reading
        # powershell.toml, a file that is there and well formed. A process of
        # its own, since this one loaded its library at its own import.
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-runtime-library'
        [string] $manifest = Join-Path -Path $script:Output -ChildPath 'Xmip.PowerShell.psd1'
        [string] $command = @"
`$env:XMIP_RUNTIME_LIBRARY = '$missing'
try { Import-Module -Name '$manifest' -ErrorAction Stop; 'imported' }
catch { `$_.Exception.Message }
"@
        [string] $shell = [Environment]::ProcessPath
        [string] $said = -join @(& $shell -NoProfile -NonInteractive -Command $command 2>&1)

        $said | Should-BeLikeString "*no runtime library at $missing*"
        $said | Should-BeLikeString '*Build-XmipRuntimeLibrary*'
        $said | Should-NotBeLikeString '*powershell.toml*'
    }
}

Describe 'The prompt reads its surface from the document beside the module' {
    # ADR-0052 clause 3: the surface a host reads is stated in its
    # configuration, never guessed. The module's document ships beside it and
    # is read through the same choice as the GUI hosts and the executable.
    It 'ships powershell.toml beside the module' {
        [string] $document = Join-Path -Path $script:Output -ChildPath 'powershell.toml'

        Test-Path -LiteralPath $document | Should-BeTrue
        $document | Should-BeLikeString "*$([Xmip.PowerShell.ModuleSurface]::ConfigurationFile)"
    }

    It 'chains to the prompt a provider module exported, as posh-git does' {
        # 2026-09-15: the git segment vanished because the module looked only
        # for a global prompt function. 2026-09-18: ours sits where posh-git
        # puts a repository's state, after what was in force and before its
        # closing ">", not in front of the whole prompt.
        # The same day: nothing to say is nothing on the line, as posh-git
        # outside a repository, so the segment shows once a snapshot is read.
        [string] $fixture = Join-Path -Path $script:Fixtures -ChildPath 'snapshot.xmip'
        [Xmip.PowerShell.PromptMonitor]::Follow((
                Join-Path -Path $TestDrive -ChildPath 'no-such-snapshot.xmip'))
        Start-Sleep -Milliseconds 500
        [string] $silent = -join @(& (Get-Item -Path Function:\prompt).ScriptBlock)
        $silent | Should-Be 'provider> '

        [Xmip.PowerShell.PromptMonitor]::Follow($fixture)
        [string] $plain = ''

        foreach ($attempt in 1..40) {
            [string] $rendered = -join @(& (Get-Item -Path Function:\prompt).ScriptBlock)
            $plain = $rendered -replace '\e\[[0-9;]*m', ''
            if ($plain -like '*`[R*') { break }
            Start-Sleep -Milliseconds 100
        }

        $plain | Should-MatchString '^provider \[R.+\]> $'
        (Get-Item -Path Function:\prompt).Module.Name | Should-Be 'Xmip.PowerShell'
    }

    It 'reads a snapshot in pwsh, so every assembly it needs lies beside it' {
        # 2026-09-15: the build copied only the Xmip assemblies, and the prompt
        # said [Xmip unavailable] for a document it could not read. Reading a
        # published snapshot here loads the TOML reader and the configuration
        # abstractions in the session, which is what a prompt does.
        [string] $fixture = Join-Path -Path $script:Fixtures -ChildPath 'snapshot.xmip'
        [string] $document = Join-Path -Path $script:Output -ChildPath 'powershell.toml'

        [Xmip.Surface.SnapshotOperator]::new($fixture).Health('xmip:///').Count | Should-Be 5
        $shipped = [Xmip.Surface.TomlDocument]::Read($document)
        $shipped['Xmip:Surface'] |
            Should-Be 'snapshot' -Because 'the shipped document follows a roll'
        $shipped['Xmip:Snapshot'] | Should-BeLikeString '*?-snapshot.xmip'
    }

    It 'follows the snapshot the session names, over the one the document ships' {
        # 2026-09-18: the owner rolled one cluster and the prompt sat on another,
        # the file the shipped document names. Start-XmipTest now says which
        # file its roll publishes, through this.
        [string] $fixture = Join-Path -Path $script:Fixtures -ChildPath 'snapshot.xmip'

        [Xmip.PowerShell.PromptMonitor]::Follow($fixture)

        [string] $said = ''
        foreach ($attempt in 1..40) {
            $said = [Xmip.PowerShell.PromptMonitor]::Current.Text
            if ($said -like '`[R*') { break }
            Start-Sleep -Milliseconds 100
        }

        $said | Should-BeLikeString '`[R* P* S* T* F*]'
    }

    It 'says a rate once a publisher has published twice, and a dash before that' {
        # The owner, 2026-09-20: the number has to mean something over time.
        # The interval is the reader's own, between the two publications it
        # saw, because a published snapshot carries no clock for its counts.
        [string] $moving = Join-Path -Path $TestDrive -ChildPath 'rate.xmip'
        [string] $name = $script:Cluster.Name
        [string] $scope = $script:Cluster.Scope

        function Write-Publication {
            param([int] $Streams, [int] $Journeys)

            @"
source = "rate test"
node = "$scope"

[[records]]
scope = "$scope/ReceiveLocation/a"
state = "fine"
severity = 0
evidence = ""
observed_unix_nanos = 1789111688000000000
# Each count at the kind its stage configures: the letters read the stages.

[[counts]]
counted = "streams"
value = $Streams
scope = "$scope/ReceiveLocation"

[[counts]]
counted = "journeys"
value = $Journeys
scope = "$scope/Subscription"
"@ | Set-Content -LiteralPath $moving -Encoding utf8
        }

        try {
            Write-Publication -Streams 1000 -Journeys 200
            [Xmip.PowerShell.PromptMonitor]::Follow($moving)

            [string] $first = ''
            foreach ($attempt in 1..40) {
                $first = [Xmip.PowerShell.PromptMonitor]::Current.Text
                if ($first -like "``[$name*") { break }
                Start-Sleep -Milliseconds 100
            }

            $first | Should-Be "[$name ≡ R– P– S–]" -Because 'one publication is no interval'

            Start-Sleep -Seconds 1
            Write-Publication -Streams 3000 -Journeys 400

            [string] $second = ''
            foreach ($attempt in 1..40) {
                $second = [Xmip.PowerShell.PromptMonitor]::Current.Text
                if ($second -like '*R:*') { break }
                Start-Sleep -Milliseconds 100
            }

            $second | Should-BeLikeString "``[$name ≡ R:* P:* S–]"
        }
        finally {
            [Xmip.PowerShell.PromptMonitor]::Stop()
        }
    }

    It 'shows retry age and delivery rates beside the current backlog' {
        $scope = "$($script:Cluster.Scope)/node/$($script:Cluster.Nodes[0])"
        $port = "$scope/SendPort/Orders"
        $now = [DateTimeOffset]::UtcNow
        $watch = [Xmip.Surface.FigureWatch]::new()
        foreach ($step in 0..1) {
            $at = $now.AddMinutes($step)
            [Xmip.Surface.ScopeCount[]] $counts = @(
                [Xmip.Surface.ScopeCount]::new($scope, 'PublisherStartedNs', 1, $at)
                [Xmip.Surface.ScopeCount]::new($port, 'Retrying', 4, $at)
                [Xmip.Surface.ScopeCount]::new($port, 'RetryOldestMs', 7000, $at)
                [Xmip.Surface.ScopeCount]::new($port, 'RetryAttempts', (3 * $step), $at)
                [Xmip.Surface.ScopeCount]::new($port, 'RetrySuccesses', $step, $at)
            )
            $index = [Xmip.Surface.ScopeIndex]::Build([Xmip.Operate.HealthRecord[]] @(), $counts, (1 + $step), 'test')
            $flow = $watch.SeeScope($index, $scope, $at)
        }
        $segment = [Xmip.PowerShell.SegmentRender]::Render($index, $watch.Current, $flow)
        $segment.Text | Should-BeLikeString '*T:4 oldest 7 s*3 retry attempts/min*1 successful retry/min*'
    }

    It 'shows current retry depth beside rates and the color carries the mood' {
        # The owner, 2026-09-15: Receive, Process, Send, reTries and Failures,
        # in red, yellow and green — space on a console line is precious. And
        # 2026-09-20: every letter is what is moving now, per second, and the
        # line does not spell /s out five times. A total is bounded by uptime
        # and means nothing over time; a rate is bounded by throughput and can
        # say stalled.
        $seen = [DateTimeOffset]::UtcNow
        $leaf = [Xmip.Operate.HealthRecord]
        # Three scopes at the root that share no name, named as the test
        # cluster's first three nodes are.
        [string[]] $top = @($script:Cluster.Nodes[0..2] | ForEach-Object { "xmip:///$_" })
        [Xmip.Operate.HealthRecord[]] $records = @(
            $leaf::new("$($top[0])/ReceiveLocation/orders", 'Fine', 0, '', $seen)
            $leaf::new("$($top[1])/Subscription/ok", 'Stressed', 55, 'x', $seen)
            $leaf::new("$($top[2])/SendPort/bill", 'Done', 95, 'x', $seen)
        )
        [Xmip.Surface.ScopeCount[]] $counts = @()
        $index = [Xmip.Surface.ScopeIndex]::Build($records, $counts, 1, 'test')
        $figures = [Xmip.Surface.Figures]::new('xmip:///', 12, 10, 11, 4096, 1, 0, $null)
        # T comes directly from the current queue depth.
        $flow = [Xmip.Surface.FigureFlow]::new(
            [double] 12, [double] 11, [double] 10, [double] 1, [double] 2)
        $segment = [Xmip.PowerShell.SegmentRender]::Render($index, $figures, $flow)

        # 2026-09-18: T and F are there only when there are any; F0 is not said.
        $segment.Text | Should-Be '[R:12 P:11 S:10 T:1]'
        $segment.Parts[0].Color | Should-Be 'Yellow' -Because 'the brackets are posh-git yellow'
        $segment.Parts[1].Color | Should-Be 'Cyan' -Because 'receive is fine, in posh-git cyan'
        $segment.Parts[2].Color | Should-Be 'Yellow' -Because 'process is stressed'
        $segment.Parts[3].Color | Should-Be 'Red' -Because 'send is done'
        $segment.Parts[4].Color | Should-Be 'Yellow' -Because 'one retrying'

        $failing = [Xmip.Surface.Figures]::new('xmip:///', 12, 10, 11, 4096, 0, 2, $null)
        $failed = [Xmip.PowerShell.SegmentRender]::Render($index, $failing, $flow)
        $failed.Text | Should-Be '[R:12 P:11 S:10 F:2]'
        $failed.Parts[4].Color | Should-Be 'Red' -Because 'two failed'

        # The owner, 2026-09-18: posh-git's look. Every stage fine and nothing
        # retrying or failed is square, and says so with posh-git's own sign.
        [Xmip.Operate.HealthRecord[]] $fine = @(
            $leaf::new("$($top[0])/ReceiveLocation/orders", 'Fine', 0, '', $seen)
            $leaf::new("$($top[1])/Subscription/ok", 'Fine', 0, '', $seen)
            $leaf::new("$($top[2])/SendPort/bill", 'Fine', 0, '', $seen)
        )
        $allFine = [Xmip.Surface.ScopeIndex]::Build($fine, $counts, 2, 'test')
        $calm = [Xmip.Surface.Figures]::new('xmip:///', 12, 10, 11, 4096, 0, 0, $null)
        $square = [Xmip.PowerShell.SegmentRender]::Render($allFine, $calm, $flow)
        $square.Text | Should-Be '[≡ R:12 P:11 S:10]' -Because 'three nodes share no name'
        $square.Parts[1].Color | Should-Be 'Cyan' -Because 'the sign is posh-git cyan'

        # posh-git's order, [main ≡ +0 ~1 -0]: what the prompt is at, its sign
        # when square, then the counts. At one node it is the node's name; at
        # a cluster, the cluster's; the System Tests' `node` segment names nothing.
        [string] $cluster = $script:Cluster.Name
        [string] $node = $script:Cluster.Nodes[0]
        [string] $here = "$($script:Cluster.Scope)/node/$node"
        [Xmip.Operate.HealthRecord[]] $oneNode = @(
            $leaf::new("$here/ReceiveLocation/a", 'Fine', 0, '', $seen)
            $leaf::new("$here/SendPort/b", 'Fine', 0, '', $seen)
        )
        $atNode = [Xmip.Surface.ScopeIndex]::Build($oneNode, $counts, 3, 'test')
        [Xmip.PowerShell.SegmentRender]::At($atNode) | Should-Be $node
        [Xmip.PowerShell.SegmentRender]::Render($atNode, $calm, $flow).Text |
            Should-Be "[$node ≡ R:12 P:11 S:10]"

        # A roll of one test shares its scenario too; the prompt is at the
        # cluster still, even when HeavyPayload is the only scenario.
        [string] $test = "$($script:Cluster.Scope)/heavy-payload/Subscription"
        [Xmip.Operate.HealthRecord[]] $oneTest = @(
            $leaf::new("$test/tcp/json", 'Fine', 0, '', $seen)
            $leaf::new("$test/udp/xml", 'Fine', 0, '', $seen)
        )
        $atOneTest = [Xmip.Surface.ScopeIndex]::Build($oneTest, $counts, 5, 'test')
        [Xmip.PowerShell.SegmentRender]::At($atOneTest) | Should-Be $cluster

        # At the cluster, the short name its publisher says; a node is its own
        # name (ADR-0028, amendment 2026-11-28).
        $naming = [Xmip.Operate.PublishedNaming]::new('Ab', '')
        $named = [Xmip.Surface.ClusterNamed]::new($cluster, $naming)
        [Xmip.PowerShell.SegmentRender]::Render($atOneTest, $calm, $flow, $null, 0, $named).Text |
            Should-Be '[Ab ≡ R:12 P:11 S:10]'
        [Xmip.PowerShell.SegmentRender]::Render($atNode, $calm, $flow, $null, 0, $named).Text |
            Should-Be "[$node ≡ R:12 P:11 S:10]"

        [Xmip.Operate.HealthRecord[]] $twoNodes = @(
            $leaf::new("$here/ReceiveLocation/a", 'Fine', 0, '', $seen)
            $leaf::new("$($script:Cluster.Scope)/node/$($script:Cluster.Nodes[2])/SendPort/b",
                'Done', 95, 'x', $seen)
        )
        $atCluster = [Xmip.Surface.ScopeIndex]::Build($twoNodes, $counts, 4, 'test')
        $troubled = [Xmip.PowerShell.SegmentRender]::Render($atCluster, $calm, $flow)
        $troubled.Text | Should-Be "[$cluster R:12 P:11 S:10]" -Because 'not square, no sign'
        $troubled.Parts[1].Color | Should-Be 'Red' -Because 'the name wears the worst stage'
        [Xmip.PowerShell.SegmentRender]::Render($allFine, $failing, $flow).Text |
            Should-Be '[R:12 P:11 S:10 F:2]' -Because 'a failure is not square'

        $quiet = [Xmip.Surface.Figures]::new('xmip:///', 12, 10, 11, 4096, $null, $null, $null)
        [Xmip.PowerShell.SegmentRender]::Render($index, $quiet, $flow).Text |
            Should-Be '[R:12 P:11 S:10]' -Because 'no T or F published is no T or F'
    }

    It 'shows a rate it cannot compute as a dash, and a stalled one as zero' {
        # The owner, 2026-09-20: 0 means stalled, so "not known yet" must not
        # be written 0 — it is the dash an unpublished figure already gets.
        $empty = [Xmip.Surface.ScopeIndex]::Empty('test')
        $none = [Xmip.Surface.Figures]::None('xmip:///')

        $nothing = [Xmip.PowerShell.SegmentRender]::Render(
            $empty, $none, [Xmip.Surface.FigureFlow]::Unknown)
        $nothing.Text | Should-Be '[R– P– S–]'
        $nothing.Parts[1].Color | Should-Be 'DarkGray'

        # One publication is no interval: the figures are there and the rate
        # is not.
        $first = [Xmip.Surface.Figures]::new('xmip:///', 5000, 640, 660, 0, $null, $null, $null)
        $opening = [Xmip.Surface.FigureFlow]::Between($first, $null, [TimeSpan]::Zero)
        [Xmip.PowerShell.SegmentRender]::Render($empty, $first, $opening).Text |
            Should-Be '[R– P– S–]' -Because 'not known yet is not stalled'

        # Two publications and nothing moved: stalled, and it says so.
        $stalled = [Xmip.Surface.FigureFlow]::Between(
            $first, $first, [TimeSpan]::FromSeconds(2))
        [Xmip.PowerShell.SegmentRender]::Render($empty, $first, $stalled).Text |
            Should-Be '[R:0 P:0 S:0]'

        # And two that moved: the rate is per second over the interval, and
        # not one letter on the line spells the unit (the owner, 2026-09-20:
        # *the Xmip Prompt does not need /s spelled out*).
        $quiet = [Xmip.Surface.Figures]::new('xmip:///', 5000, 640, 660, 0, 0, 0, $null)
        $later = [Xmip.Surface.Figures]::new('xmip:///', 5600, 700, 720, 0, 3, 1, $null)
        $moving = [Xmip.Surface.FigureFlow]::Between(
            $later, $quiet, [TimeSpan]::FromSeconds(5))
        [Xmip.PowerShell.SegmentRender]::Render($empty, $later, $moving).Text |
            Should-Be '[R:120 P:12 S:12 T:3 F:0.2]' -Because 'three remain queued'

        $settled = [Xmip.Surface.FigureFlow]::Between(
            $later, $later, [TimeSpan]::FromSeconds(5))
        [Xmip.PowerShell.SegmentRender]::Render($empty, $later, $settled).Text |
            Should-Be '[R:0 P:0 S:0 T:3 F:0]' -Because 'three are still waiting'

        $opened = [Xmip.Surface.FigureFlow]::Between($later, $null, [TimeSpan]::Zero)
        [Xmip.PowerShell.SegmentRender]::Render($empty, $later, $opened).Text |
            Should-Be '[R– P– S– T:3 F–]' -Because 'not known yet is not none'
    }

    It 'paints a short number hotter where it rises and icier where it falls' {
        # The owner, 2026-09-18: 5.3K is 5.3K for a long while, so the color
        # of the number says which way it is going; the letter keeps the mood.
        # Since 2026-09-20 the number is a rate, so the color says whether the
        # rate is climbing — acceleration, which no digit on the line shows.
        [Xmip.PowerShell.SegmentRender]::Trend(5400, 5300) | Should-Be 'DarkYellow'
        [Xmip.PowerShell.SegmentRender]::Trend(6000, 5000) | Should-Be 'Magenta'
        [Xmip.PowerShell.SegmentRender]::Trend(5300, 5400) | Should-Be 'DarkCyan'
        [Xmip.PowerShell.SegmentRender]::Trend(4000, 5000) | Should-Be 'Blue'
        [Xmip.PowerShell.SegmentRender]::Trend(5300, 5300) | Should-BeNull
        [Xmip.PowerShell.SegmentRender]::Trend(5300, $null) | Should-BeNull
        [Xmip.PowerShell.SegmentRender]::Trend(900, 100) |
            Should-BeNull -Because 'a number written in full shows its own movement'

        $seen = [DateTimeOffset]::UtcNow
        [Xmip.Operate.HealthRecord[]] $records = @(
            [Xmip.Operate.HealthRecord]::new(
                "$($script:Cluster.Scope)/ReceiveLocation/a", 'Fine', 0, '', $seen)
        )
        [Xmip.Surface.ScopeCount[]] $counts = @()
        $index = [Xmip.Surface.ScopeIndex]::Build($records, $counts, 1, 'test')
        $figures = [Xmip.Surface.Figures]::None('xmip:///')
        $then = [Xmip.Surface.FigureFlow]::new([double] 5300, [double] 60, [double] 60)
        $now = [Xmip.Surface.FigureFlow]::new([double] 5400, [double] 60, [double] 60)
        $segment = [Xmip.PowerShell.SegmentRender]::Render($index, $figures, $now, $then)

        $segment.Text | Should-BeLikeString '*R:5.4K P:60 S:60*'
        ($segment.Parts | Where-Object Text -EQ 'R:').Color | Should-Be 'Cyan'
        ($segment.Parts | Where-Object Text -EQ '5.4K').Color | Should-Be 'DarkYellow'
    }

    It 'says there is another cluster when the session named more than one' {
        # ADR-0052, amendment 2026-09-20: Start-XmipTest followed whichever
        # roll started last, and with two rolling the segment read as the whole
        # estate. The prompt still reads one publication — a mood over two
        # clusters is at a scope in neither tree — and now says how many it is
        # not showing. Nothing beside is nothing on the line.
        $seen = [DateTimeOffset]::UtcNow
        $leaf = [Xmip.Operate.HealthRecord]
        [string] $cluster = $script:Cluster.Name
        [Xmip.Operate.HealthRecord[]] $records = @(
            $leaf::new("$($script:Cluster.Scope)/node/$($script:Cluster.Nodes[0])/ReceiveLocation/a",
                'Fine', 0, '', $seen)
            $leaf::new("$($script:Cluster.Scope)/node/$($script:Cluster.Nodes[2])/SendPort/b",
                'Done', 95, 'x', $seen)
        )
        [Xmip.Surface.ScopeCount[]] $counts = @()
        $index = [Xmip.Surface.ScopeIndex]::Build($records, $counts, 1, 'test')
        $figures = [Xmip.Surface.Figures]::new('xmip:///', 12, 10, 11, 4096, 0, 0, $null)
        $flow = [Xmip.Surface.FigureFlow]::new([double] 12, [double] 11, [double] 10)

        [Xmip.PowerShell.SegmentRender]::Render($index, $figures, $flow, $null, 0).Text |
            Should-Be "[$cluster R:12 P:11 S:10]" -Because 'one cluster says nothing of others'

        $ofTwo = [Xmip.PowerShell.SegmentRender]::Render($index, $figures, $flow, $null, 1)
        $ofTwo.Text | Should-Be "[$cluster+1 R:12 P:11 S:10]"
        ($ofTwo.Parts | Where-Object Text -EQ $cluster).Color |
            Should-Be 'Red' -Because 'the name still wears the worst stage'
        ($ofTwo.Parts | Where-Object Text -EQ '+1 ').Color |
            Should-Be 'DarkGray' -Because 'what is not shown is gray, as an unpublished figure is'
    }

    It 'follows one roll and counts the others the session named beside it' {
        [string] $fixture = Join-Path -Path $script:Fixtures -ChildPath 'cluster.xmip'
        [string] $beside = Join-Path -Path $script:Fixtures -ChildPath 'cluster-cl2.xmip'

        # Named by the session, never counted from files on disk: a surface is
        # stated (ADR-0052 clause 3). The followed one among them is not an
        # "other", however the caller lists them.
        [Xmip.PowerShell.PromptMonitor]::Follow($fixture, @($fixture, $beside))

        # The fixture followed is the test cluster's.
        [string] $cluster = $script:Cluster.Name
        [string] $said = ''
        foreach ($attempt in 1..40) {
            $said = [Xmip.PowerShell.PromptMonitor]::Current.Text
            if ($said -like "``[$cluster+1*") { break }
            Start-Sleep -Milliseconds 100
        }

        $said | Should-BeLikeString "``[$cluster+1 *]"

        [Xmip.PowerShell.PromptMonitor]::Follow($fixture)

        foreach ($attempt in 1..40) {
            $said = [Xmip.PowerShell.PromptMonitor]::Current.Text
            if ($said -like "``[$cluster *") { break }
            Start-Sleep -Milliseconds 100
        }

        $said | Should-BeLikeString "``[$cluster *]" -Because 'one roll alone says nothing of others'
    }

    It 'paints every mood by the color name the shared English gives it' {
        # One mood-to-color map, in Xmip.Surface; the prompt paints the name
        # in posh-git's palette (ADR-0041, ADR-0052 amendments 2026-09-15).
        $expected = @{
            Fine = 'Cyan'; Paused = 'Yellow'; Working = 'Yellow'; Stressed = 'Yellow'
            Exhausted = 'Red'; Done = 'Red'; Holding = 'Red'
        }

        foreach ($mood in [System.Enum]::GetValues([Xmip.Abi.Operate.HealthState])) {
            [string] $color = [Xmip.Surface.English]::Color($mood)

            [Xmip.PowerShell.SegmentRender]::Traffic($mood) |
                Should-Be (
                    [Xmip.PowerShell.SegmentRender]::Paint($color)) -Because "$mood is $color"
            [Xmip.PowerShell.SegmentRender]::Traffic($mood) |
                Should-Be $expected["$mood"] -Because "$mood is $color"
        }

        [Xmip.PowerShell.SegmentRender]::Traffic($null) | Should-Be 'DarkGray'
        [Xmip.PowerShell.SegmentRender]::Paint('muted') | Should-Be 'DarkGray'
    }
}

Describe 'The two acts the boundary carries' {
    # ADR-0027 clause 5: pause and resume, and nothing that stops what it
    # watches. A Start-, Stop- or Restart-XmipScope appearing here is a
    # cmdlet the boundary cannot honor.
    It 'exports Suspend-XmipScope and Resume-XmipScope' {
        foreach ($name in @('Suspend-XmipScope', 'Resume-XmipScope')) {
            $script:Module.ExportedCmdlets.Keys | Should-ContainCollection $name
        }
    }

    It 'exports no start, stop or restart' {
        foreach ($name in @('Start-XmipScope', 'Stop-XmipScope', 'Restart-XmipScope')) {
            $script:Module.ExportedCmdlets.Keys | Should-NotContainCollection $name
        }
    }

    It 'supports -WhatIf on both, because both change the estate' {
        foreach ($name in @('Suspend-XmipScope', 'Resume-XmipScope')) {
            $script:Module.ExportedCmdlets[$name].Parameters.Keys | Should-ContainCollection 'WhatIf'
        }
    }
}

Describe 'ConvertFrom-XmipStatus' {
    It 'explains success as success' {
        [PSObject] $ok = ConvertFrom-XmipStatus -Code 0

        $ok.Name | Should-Be 'Ok'
        $ok.Retryable | Should-BeFalse
        $ok.Terminal | Should-BeFalse
    }

    It 'says so rather than throwing on a code it does not know' {
        # A number that is not a status is data, not an exception. A module
        # returning something unexpected must not take the operator's session
        # down with it.
        [PSObject] $answer = ConvertFrom-XmipStatus -Code 4711

        # The one StatusMeaning xmip status renders, so the same word.
        $answer.Name | Should-Be 'unknown'
        $answer.Known | Should-BeFalse
        $answer.Code | Should-Be 4711
    }

    It 'takes codes from the pipeline, one object out per code' {
        [PSObject[]] $answer = @(0, -1, -21 | ConvertFrom-XmipStatus)

        $answer.Count | Should-Be 3
        $answer[0].Name | Should-Be 'Ok'
        $answer[1].Name | Should-Be 'Invalid'
        $answer[2].Name | Should-Be 'Timeout'
    }

    It 'emits objects rather than text' {
        # ADR-0014's reason for this surface existing. A rendered string
        # cannot be filtered, compared or piped, and a caller that has to
        # parse one is back to scraping.
        [PSObject] $answer = ConvertFrom-XmipStatus -Code -21

        $answer | Should-NotHaveType ([string])
        $answer.PSObject.Properties.Name | Should-ContainCollection 'Retryable'
    }
}

Describe 'Get-XmipAbi' {
    It 'names the library the way this platform does' {
        # Section 1 of the header. Getting this wrong means the probe looks
        # for a file that is never there, on whichever platform nobody tested.
        [string] $name = (Get-XmipAbi).ModuleLibraryFileName

        if ($IsWindows) {
            $name | Should-BeLikeString '*.dll'
        }
        elseif ($IsMacOS) {
            $name | Should-BeLikeString 'lib*.dylib'
        }
        else {
            $name | Should-BeLikeString 'lib*.so'
        }
    }
}

Describe 'Staging an Integration' {
    It 'previews both operations without creating files or connecting to a runtime' {
        $package = Join-Path $TestDrive 'package.toml'
        $output = Join-Path $TestDrive 'review.xmip'
        Export-XmipIntegration -Path 'dev.xmip' -Name 'Orders' -OutFile $package -WhatIf
        Import-XmipIntegration -Path 'site.xmip' -Package $package -OutFile $output -WhatIf
        Test-Path -LiteralPath $package | Should-BeFalse
        Test-Path -LiteralPath $output | Should-BeFalse
    }
}

Describe 'Get-XmipAbi, both boundaries' {
    It 'says the operator boundary beside the module boundary, as xmip abi does' {
        # Until 2026-09-24 the cmdlet said only the module boundary.
        $abi = Get-XmipAbi

        $abi.OperateEntrypoint | Should-Be 'xmip_operate_v1'
        $abi.ModuleEntrypoint | Should-Be 'xmip_create_module_v1'
        $abi | Should-HaveType ([Xmip.Operate.AbiBoundaries])
    }
}

Describe 'The cmdlets read the surface xmip reads' {
    # ADR-0052 clause 1: one precedence (SurfaceChoice.Stated) and one
    # selection (ScopeSelection) for the executable and this module. Until
    # 2026-09-24 every cmdlet demanded -Library and took a scope literally.
    BeforeAll {
        [string] $script:Fixture = Join-Path -Path $script:Fixtures -ChildPath 'snapshot.xmip'
    }

    It 'names no library as mandatory, and takes the scope first' {
        foreach ($name in @('Get-XmipHealth', 'Suspend-XmipScope', 'Resume-XmipScope',
                'Test-XmipNodeConfiguration')) {
            $library = $script:Module.ExportedCmdlets[$name].Parameters['Library']
            $library.Attributes.Where({ $_ -is [Parameter] }).Mandatory |
                Should-NotContainCollection $true -Because "$name finds the runtime by the one rule"
        }

        foreach ($name in @('Get-XmipHealth', 'Suspend-XmipScope', 'Resume-XmipScope')) {
            $parameters = $script:Module.ExportedCmdlets[$name].Parameters
            $parameters.Keys | Should-ContainCollection 'Snapshot'
            $parameters.Keys | Should-ContainCollection 'Remote'
            $parameters.Keys | Should-ContainCollection 'Local'
        }
    }

    It 'follows a node on this machine at its local endpoint, over gRPC' {
        # ADR-0014, amendment 2026-10-13: a local node is operated over its
        # operate listener's local endpoint, never by loading the runtime here.
        # Short: on Linux the name is twice in a socket's path, which holds at
        # most 107 bytes; a whole GUID took it to 136 on the test computer.
        [string] $endpoint = "xmip-pester-local-$([guid]::NewGuid().ToString('n').Substring(0, 8))"
        [string] $reason = ''
        # The account this test runs as, as the runtime's gate names it,
        # listed an Observer: a caller no list names reads nothing.
        $me = $null
        [Xmip.Surface.RuntimeLibrary]::Rules.SecurityRoles.TryProcess([ref] $me, [ref] $reason) |
            Should-BeTrue -Because $reason
        [string[]] $observers = @($me.Name)
        $me.Dispose()
        $served = $null
        [Xmip.Surface.RuntimeLibrary]::Rules.Remotes.TryServeLocal(
            $endpoint, $observers, [string[]] @(), [string[]] @(), 'pester-local',
            [ref] $served, [ref] $reason) | Should-BeTrue -Because $reason
        try {
            $served.Post([System.IO.File]::ReadAllText($script:Fixture))
            [object[]] $records = @(Get-XmipHealth -Local $endpoint -Scope 'xmip:///')

            $records.Count | Should-Be 5
            $records[0] | Should-HaveType ([Xmip.Operate.HealthRecord])
        }
        finally {
            $served.Dispose()
        }
    }

    It 'answers for the whole cluster at a node that gathers it, and the prompt names it' {
        # The design approved 2026-11-12, section 3.5: at a node declaring the
        # monitoring role a cmdlet and the prompt follow the cluster's view it
        # gathers, decided by the node's answer and never by its name; each
        # record's Source says who gathered it, in the node's own words.
        # Short, as the local endpoint above.
        [string] $endpoint =
        "xmip-pester-gathered-$([guid]::NewGuid().ToString('n').Substring(0, 8))"
        [string] $reason = ''
        $me = $null
        [Xmip.Surface.RuntimeLibrary]::Rules.SecurityRoles.TryProcess([ref] $me, [ref] $reason) |
            Should-BeTrue -Because $reason
        [string[]] $observers = @($me.Name)
        $me.Dispose()
        $served = $null
        [Xmip.Surface.RuntimeLibrary]::Rules.Remotes.TryServeLocal(
            $endpoint, $observers, [string[]] @(), [string[]] @(), 'pester-gathered',
            [ref] $served, [ref] $reason) | Should-BeTrue -Because $reason
        [string] $name = $script:Cluster.Name
        [string] $words = "$name, gathered by a monitoring node: 2 of 2 nodes reached"
        [string] $reached = @(
            foreach ($node in $script:At) {
                "[[records]]`nscope = `"$node/reached`"`nstate = `"fine`"`nseverity = 0`n" +
                "evidence = `"`"`nobserved_unix_nanos = 1789111688000000000`n"
            }
        ) -join "`n"
        try {
            $served.Post([System.IO.File]::ReadAllText($script:Fixture))
            $served.PostCluster(
                "source = `"$words`"`nnode = `"$($script:Cluster.Scope)`"`n`n$reached")
            [object[]] $records = @(Get-XmipHealth -Local $endpoint -Scope $script:Cluster.Scope)

            $records.Count | Should-Be $script:At.Count
            $records[0].Source | Should-Be "LOCAL — $endpoint — $words"

            [Xmip.PowerShell.PromptMonitor]::Follow(
                [Xmip.Surface.SurfaceLine]::new($null, $null, $null, $endpoint))
            [string] $said = ''
            foreach ($attempt in 1..40) {
                $said = [Xmip.PowerShell.PromptMonitor]::Current.Text
                if ($said -like "``[$name*") { break }
                Start-Sleep -Milliseconds 100
            }

            $said | Should-BeLikeString "``[$name *]" -Because 'the prompt is at the cluster'
        }
        finally {
            $served.Dispose()
        }
    }

    It 'ends with why the node -Local names does not answer' {
        { Get-XmipHealth -Local 'xmip-pester-nobody-listens' -Scope 'xmip:///' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*LOCAL — xmip-pester-nobody-listens unreachable*'
    }

    It 'reads a snapshot the line names, worst first' {
        [object[]] $records = @(Get-XmipHealth -Snapshot $script:Fixture -Scope 'xmip:///')

        $records.Count | Should-Be 5
        $records[0] | Should-HaveType ([Xmip.Operate.HealthRecord])
        "$($records[0].State)" | Should-Be 'Done'
    }

    It 'answers a wildcard for every scope it names' {
        [object[]] $records = @(Get-XmipHealth -Snapshot $script:Fixture -Scope 'xmip:///*')

        $records.Count | Should-Be 5
    }

    It 'says the cluster as every surface shows it, its short name and its tooltip' {
        # ADR-0028, amendment 2026-11-28: the runtime's rule, read through
        # Xmip.Surface; the module writes none of it.
        [string] $named = Join-Path -Path $TestDrive -ChildPath 'named.xmip'
        Set-Content -LiteralPath $named -Value (
            (Get-Content -LiteralPath $script:Fixture -Raw) +
            "`n[cluster]`nshort_name = `"Ab`"`nfile = `"c/a-file.xmip`"`n")
        [object[]] $records = @(Get-XmipHealth -Snapshot $named -Scope 'xmip:///')

        $records[0].Cluster | Should-Be 'Ab'
        $records[0].ClusterTitle | Should-BeLikeString 'a-file · short name Ab*from c/a-file.xmip'
        @(Get-XmipHealth -Snapshot $script:Fixture -Scope 'xmip:///')[0].ClusterTitle |
            Should-NotBeLikeString '*short name*' -Because 'a publisher saying nothing shows the name'
    }

    It 'says From and To on every record and row, in the runtime''s words' {
        # The owner, 2026-11-10: from and to in every observation (ADR-0052,
        # amendment 2026-11-11). Said once in observe, read through
        # Xmip.Surface; the module writes none of it.
        [string] $node = "$($script:Cluster.Scope)/node/$script:Receiver"
        [string] $served = Join-Path -Path $TestDrive -ChildPath 'from-to.xmip'
        @"
node = "$($script:Cluster.Scope)"

[[records]]
scope = "$node/ReceiveLocation/In"
state = "stressed"
severity = 60
evidence = "a document no Subscription takes was dropped"

[[subscriptions]]
node = "$node"
name = "onward"
send_ports = ["Out"]

[topology]
observed_unix_nanos = 5

[[topology.nodes]]
id = "node/$script:Receiver/receive/In"
kind = "endpoint"
scope = "$node/ReceiveLocation/In"

[[topology.links]]
id = "in"
from = "node/$script:Receiver/receive/In"
to = "node/$script:Receiver/process/onward"
"@ | Set-Content -LiteralPath $served -Encoding utf8

        $record = @(Get-XmipHealth -Snapshot $served -Scope "$node/ReceiveLocation")[0]
        $record.From | Should-Be "In [$script:Receiver]"
        $record.To | Should-Be 'Out'
        $row = Get-XmipScope -Snapshot $served -Scope "$node/ReceiveLocation/In"
        $row.CameFrom | Should-Be "In [$script:Receiver]"
        $row.WentTo | Should-Be 'Out'
    }

    It 'says which Location takes large Messages as the node said it' {
        # ADR-0018, amendment 2026-12-03: a Location whose Location and Port
        # say allow_large_message publishes so in its evidence, which the
        # module shows as given and adds nothing to.
        [string] $node = "$($script:Cluster.Scope)/node/$script:Receiver"
        [string] $said = 'started at /in; takes large Messages'
        [string] $served = Join-Path -Path $TestDrive -ChildPath 'large.xmip'
        @"
node = "$($script:Cluster.Scope)"

[[records]]
scope = "$node/ReceiveLocation/In"
state = "fine"
severity = 0
evidence = "$said"
"@ | Set-Content -LiteralPath $served -Encoding utf8

        @(Get-XmipHealth -Snapshot $served -Scope "$node/ReceiveLocation/In")[0].Evidence |
            Should-Be $said
        (Get-XmipScope -Snapshot $served -Scope "$node/ReceiveLocation/In").Evidence |
            Should-Be $said
    }

    It 'says the pressure on what a node bounds beneath the figures, each with its meaning' {
        # ADR-0076 clause 5: a pressure mood is a row with its evidence and
        # what the mood means, its figures said beneath the six in the
        # runtime's words, and each
        # figure's meaning the runtime's (English.Meaning), never the module's.
        [string] $node = "$($script:Cluster.Scope)/node/$script:Sender"
        [string] $pool = "$node/pressure/send-pool"
        [string] $served = Join-Path -Path $TestDrive -ChildPath 'pressure.xmip'
        @"
node = "$($script:Cluster.Scope)"

[[records]]
scope = "$pool"
state = "stressed"
severity = 83
evidence = "holds 40 of 48 threads"

[[counts]]
counted = "threads"
value = 40
scope = "$pool"

[[counts]]
counted = "threads_most"
value = 48
scope = "$pool"
"@ | Set-Content -LiteralPath $served -Encoding utf8

        $row = Get-XmipScope -Snapshot $served -Scope $pool

        $row.Health | Should-Be ([Xmip.Abi.Operate.HealthState]::Stressed)
        $row.Evidence | Should-Be 'holds 40 of 48 threads'
        # The mood says what it means beside its evidence, the runtime's
        # words (observe::Health::meaning), the GUI's tooltip.
        $row.MoodMeaning | Should-Be ([Xmip.Surface.RuntimeLibrary]::Rules.Meaning($row.Health))
        $row.MoodMeaning | Should-BeLikeString 'Strained*'
        ($row | Format-List | Out-String -Width 400) |
            Should-BeLikeString '*MoodMeaning*Strained*' -Because 'Format-List shows what the mood means'
        [Xmip.Surface.English]::Pressure($row.Pressure) | Should-Be 'threads 40  threads_most 48'
        $row.Pressure.Published.Word | Should-BeCollection @('threads', 'threads_most')
        $row.Pressure.Published[1].Meaning |
            Should-Be ([Xmip.Surface.English]::Meaning([Xmip.Abi.Operate.Counted]::ThreadsMost))
        $row.Pressure.Published[1].Meaning | Should-NotBeEmptyString
        # Wide, so the figures' cell wraps only where its lines end.
        ($row | Format-Table | Out-String -Width 400) |
            Should-BeLikeString '*threads 40  threads_most 48*' -Because 'the row says it beneath its figures'
        ($row.Pressure.Published | Format-Table | Out-String -Width 400) |
            Should-BeLikeString '*Kind*Figure*Meaning*threads_most*48*' -Because 'each figure says what it means'
    }

    It 'drills from the cluster to the leaf that explains it, one level at a time' {
        # 2026-09-26: the module had no row and no figure, and Get-XmipHealth
        # answered with every leaf beneath a scope. Get-XmipScope is the row
        # xmip show and list render; a row's Worst is the next step.
        [string] $cluster = Join-Path -Path $script:Fixtures -ChildPath 'cluster.xmip'
        # The fixture is the test cluster's; its sending node holds the cause.
        [string] $leaf = "$($script:Cluster.Scope)/node/$script:Sender/SendPort/tcp/json"

        $top = Get-XmipScope -Snapshot $cluster
        $top | Should-HaveType ([Xmip.Surface.ScopeItem])
        $top.Scope | Should-Be $script:Cluster.Scope -Because 'the drill starts at the cluster'
        $top.Worst | Should-Be $leaf
        $top.Figures.Streams | Should-Be 6

        [string] $at = $top.Scope
        foreach ($step in 1..8) {
            # No row beneath is the end of the drill, an answer the count tests.
            [object[]] $beneath = @(Get-XmipScope -Snapshot $cluster -Scope "$at/*" -ErrorAction Ignore)
            if ($beneath.Count -eq 0) { break }
            $beneath[0].Worst | Should-Be $leaf -Because 'the worst row leads to the cause'
            $at = $beneath[0].Scope
        }

        $at | Should-Be $leaf
        (Get-XmipScope -Snapshot $cluster -Scope $at).Evidence |
            Should-Be '2/3 rounds passed, 1 failed'
        [string] $receiving = "$($script:Cluster.Scope)/node/$script:Receiver"
        (Get-XmipScope -Snapshot $cluster -Scope $receiving).Figures.Streams |
            Should-Be 6 -Because 'a node has figures of its own'
    }

    It 'says on a node''s row what the node is for, and on no other row' {
        # The owner, 2026-11-12: "what are nodes purpose". The words are the
        # runtime's (node::NodeRole::purpose), through Xmip.Surface's English;
        # the fixture's receiving node publishes that it declares receiving.
        [string] $cluster = Join-Path -Path $script:Fixtures -ChildPath 'cluster.xmip'
        [string] $node = "$($script:Cluster.Scope)/node/$script:Receiver"

        $row = Get-XmipScope -Snapshot $cluster -Scope $node

        $row.Purpose | Should-Be ([Xmip.Surface.English]::Purpose('receiving'))
        $row.Purpose | Should-BeLikeString 'receiving: *'
        (Get-XmipScope -Snapshot $cluster -Scope "$node/ReceiveLocation").Purpose |
            Should-BeEmptyString -Because 'a kind is no node'
        (Get-XmipScope -Snapshot $cluster).Purpose |
            Should-BeEmptyString -Because 'the cluster is no node'
        ($row | Format-Table | Out-String -Width 120) |
            Should-BeLikeString '*receiving: *' -Because 'the row shows it beneath its scope'
    }

    It 'follows, as xmip --follow does, until the pipeline is stopped' {
        # 2026-09-27: the command line followed health and measure and the
        # module could not. One follow (Xmip.Surface SurfaceFollow) for both.
        foreach ($name in @('Get-XmipHealth', 'Get-XmipScope')) {
            $script:Module.ExportedCmdlets[$name].Parameters.Keys | Should-ContainCollection 'Follow'
        }

        [string] $moving = Join-Path -Path $TestDrive -ChildPath 'follow.xmip'
        Copy-Item -LiteralPath $script:Fixture -Destination $moving
        [string] $manifest = Join-Path -Path $script:Output -ChildPath 'Xmip.PowerShell.psd1'

        $shell = [PowerShell]::Create()
        $said = [System.Management.Automation.PSDataCollection[psobject]]::new()

        try {
            $null = $shell.AddScript(
                "Import-Module '$manifest'; " +
                "Get-XmipHealth -Snapshot '$moving' -Scope 'xmip:///' -Follow")
            $null = $shell.BeginInvoke(
                [System.Management.Automation.PSDataCollection[psobject]]::new(), $said)

            foreach ($attempt in 1..100) {
                if ($said.Count -ge 5) { break }
                Start-Sleep -Milliseconds 100
            }

            $said.Count | Should-Be 5 -Because 'the answer now comes first'

            @"
node = "$($script:Cluster.Scope)"

[[records]]
scope = "$($script:Cluster.Scope)/ReceiveLocation/a"
state = "fine"
severity = 0
evidence = ""
observed_unix_nanos = 1789111688000000000
"@ | Set-Content -LiteralPath $moving -Encoding utf8
            (Get-Item -LiteralPath $moving).LastWriteTimeUtc = [DateTime]::UtcNow.AddSeconds(5)

            foreach ($attempt in 1..100) {
                if ($said.Count -ge 6) { break }
                Start-Sleep -Milliseconds 100
            }

            $said.Count | Should-Be 6 -Because 'a changed answer follows'
            $said[5].Scope | Should-Be "$($script:Cluster.Scope)/ReceiveLocation/a"
        }
        finally {
            $shell.Stop()
            $shell.Dispose()
        }
    }

    It 'refuses a pattern that names nothing, naming what there is' {
        [hashtable] $asked = @{
            Snapshot      = $script:Fixture
            Scope         = "$script:Nowhere*"
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'failure'
        }
        Get-XmipHealth @asked | Should-BeNull

        $failure.Count | Should-Be 1
        $failure[0].FullyQualifiedErrorId | Should-BeLikeString 'XmipScopePatternUnmatched*'
        $failure[0].Exception.Message | Should-BeLikeString "REFUSED*$script:Nowhere*"
    }

    It 'says nothing at a scope in the words xmip uses' {
        [hashtable] $asked = @{
            Snapshot      = $script:Fixture
            Scope         = $script:Nowhere
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'failure'
        }
        $null = Get-XmipHealth @asked

        $failure[0].Exception.Message | Should-BeLikeString "Nothing at $script:Nowhere (SNAPSHOT*"
    }

    It 'ends with the reason when the surface named does not answer' {
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-snapshot.xmip'

        { Get-XmipHealth -Snapshot $missing -Scope 'xmip:///' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*no file at*'
    }

    It 'ends with why the node -Remote names does not answer' {
        # -Remote takes a node's operate address (ADR-0014, amendment
        # 2026-10-12); the runtime judges it, and a surface that cannot reach
        # the node says so in its source.
        { Get-XmipHealth -Remote 'https://node1:7401' -Scope 'xmip:///' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*REMOTE — https://node1:7401 unreachable*'
    }

    It 'refuses to pause a snapshot, as the surface does for xmip pause' {
        [hashtable] $asked = @{
            Snapshot      = $script:Fixture
            Scope         = "xmip:///$script:Receiver"
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'failure'
        }
        Suspend-XmipScope @asked | Should-BeNull

        $failure[0].FullyQualifiedErrorId | Should-BeLikeString 'XmipScopeOperationRefused*'
        $failure[0].Exception.Message | Should-BeLikeString '*cannot be paused*'
    }

    It 'asks before each scope a wildcard names' {
        [hashtable] $asked = @{
            Snapshot      = $script:Fixture
            Scope         = 'xmip:///*'
            WhatIf        = $true
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'failure'
        }
        Resume-XmipScope @asked | Should-BeNull

        $failure.Count | Should-Be 0 -Because '-WhatIf applies nothing, so nothing is refused'
    }

    It 'ends with the reason when the runtime to validate against does not load' {
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-xmip-runtime.dll'

        { Test-XmipNodeConfiguration -Library $missing -Path $script:Fixture -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*no runtime library at*'
    }
}

Describe 'Get-XmipModuleDescriptor' {
    It 'writes an error rather than throwing when the library is not there' {
        # An operator probing a path that does not exist gets a record they
        # can inspect, and the pipeline survives to probe the next one.
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-xmip-module.dll'

        # Called plainly: a throw fails the test (Pester 6 has no Should-NotThrow).
        $null = Get-XmipModuleDescriptor -Library $missing -ErrorAction SilentlyContinue -ErrorVariable failure
    }

    It 'reports the path it was asked about' {
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-xmip-module.dll'

        [hashtable] $asked = @{
            Library       = $missing
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'failure'
        }
        $null = Get-XmipModuleDescriptor @asked

        $failure.Count | Should-BeGreaterThan 0
        $failure[0].TargetObject | Should-BeLikeString '*no-such-xmip-module.dll'
    }
}

Describe 'Every failure and every act is audited' {
    # ADR-0062: the module records as Xmip.PowerShell through the audit
    # capability in the runtime's library, which the build puts beside it.
    # The module's document names no AuditDirectory, so the capability reads
    # XMIP_AUDIT_DIRECTORY, set here for this process alone.
    BeforeAll {
        [string] $script:Fixture = Join-Path -Path $script:Fixtures -ChildPath 'snapshot.xmip'
        $script:WasAuditing = $env:XMIP_AUDIT_DIRECTORY
    }

    BeforeEach {
        [string] $stamp = [System.Guid]::NewGuid().ToString('n').Substring(0, 8)
        $script:Audit = Join-Path -Path $TestDrive -ChildPath "audit-$stamp"
        $env:XMIP_AUDIT_DIRECTORY = $script:Audit
    }

    AfterEach {
        $env:XMIP_AUDIT_DIRECTORY = $script:WasAuditing
        Remove-Item -LiteralPath $script:Audit -Recurse -Force -ErrorAction Ignore
    }

    It 'records a non-terminating error as a failure of the cmdlet' {
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-xmip-module.dll'

        $null = Get-XmipModuleDescriptor -Library $missing -ErrorAction SilentlyContinue

        [string] $text =
        Get-Content -LiteralPath (Join-Path -Path $script:Audit -ChildPath 'audit.toml') -Raw
        $text | Should-BeLikeString '*`[`[record`]`]*'
        $text | Should-BeLikeString '*program = "Xmip.PowerShell"*'
        $text | Should-BeLikeString '*action = "Get-XmipModuleDescriptor"*'
        $text | Should-BeLikeString '*phase = "Failure"*'
        $text | Should-BeLikeString '*XmipModuleUnloadable*'
    }

    It 'records a terminating error once' {
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-snapshot.xmip'

        { Get-XmipHealth -Snapshot $missing -Scope 'xmip:///' -ErrorAction Stop } | Should-Throw

        [string] $text =
        Get-Content -LiteralPath (Join-Path -Path $script:Audit -ChildPath 'audit.toml') -Raw
        $text | Should-BeLikeString '*action = "Get-XmipHealth"*'
        $text | Should-BeLikeString '*phase = "Failure"*'
        ([regex]::Matches($text, '\[\[record\]\]')).Count | Should-Be 1
    }

    It 'records an act as it begins, and its refusal as a failure' {
        [string] $paused = "xmip:///$script:Receiver"
        $null = Suspend-XmipScope -Snapshot $script:Fixture -Scope $paused -ErrorAction SilentlyContinue

        [string] $text =
        Get-Content -LiteralPath (Join-Path -Path $script:Audit -ChildPath 'audit.toml') -Raw
        $text | Should-BeLikeString '*action = "Suspend-XmipScope"*'
        $text | Should-BeLikeString '*phase = "Begin"*'
        $text | Should-BeLikeString '*phase = "Failure"*'
        $text | Should-BeLikeString "*xmip:///$script:Receiver*"
    }

    It 'says and records an act that may have been done as uncertain, never refused' {
        # A cmdlet of the test's own: no node here is lost after it was asked.
        [string] $stands = @'
using System.Management.Automation;
[Cmdlet(VerbsDiagnostic.Test, "UncertainAct")]
public sealed class TestUncertainActCommand : Xmip.PowerShell.XmipCommand
{
    protected override void Process() => Doubt("the scope", "UNCERTAIN: the line dropped", "scope");
}
'@
        [hashtable] $made = @{
            TypeDefinition       = $stands
            ReferencedAssemblies = @(
                [psobject].Assembly.Location
                [Xmip.PowerShell.XmipCommand].Assembly.Location
                'System.Runtime'
            )
            PassThru             = $true
        }
        Import-Module -Assembly (Add-Type @made).Assembly -Scope Local

        $null = Test-UncertainAct -ErrorAction SilentlyContinue -ErrorVariable doubted

        $doubted[0].FullyQualifiedErrorId | Should-BeLikeString 'XmipActUncertain*'
        [string] $text =
        Get-Content -LiteralPath (Join-Path -Path $script:Audit -ChildPath 'audit.toml') -Raw
        $text | Should-BeLikeString '*phase = "Execute"*'
        $text | Should-BeLikeString '*severity = "Warning"*'
        $text | Should-BeLikeString '*"outcome" = "uncertain"*'
        $text | Should-NotBeLikeString '*phase = "Failure"*'

        [Xmip.Surface.ObjectActed] $acted = [Xmip.Surface.ObjectActed]::new(
            "xmip:///$script:Receiver", 'orders', 'Subscription', 'Pause', 'Uncertain', 'lost')
        [string] $shown = $acted | Format-Table | Out-String -Width 300
        $shown | Should-BeLikeString '*UNCERTAIN*'
        $shown | Should-NotBeLikeString '*REFUSED*'
    }
}

Describe 'Get-XmipAudit reads the audit the module writes' {
    # ADR-0062, amendment 2026-09-29: the module reads back, through the audit
    # capability's one reader, the file its own records go to — here the
    # directory XMIP_AUDIT_DIRECTORY names for this process alone.
    BeforeAll {
        $script:WasReading = $env:XMIP_AUDIT_DIRECTORY
    }

    BeforeEach {
        [string] $stamp = [System.Guid]::NewGuid().ToString('n').Substring(0, 8)
        $script:Read = Join-Path -Path $TestDrive -ChildPath "read-$stamp"
        $env:XMIP_AUDIT_DIRECTORY = $script:Read

        # One failure recorded by a cmdlet, as any operator's would be.
        [string] $missing = Join-Path -Path $TestDrive -ChildPath 'no-such-xmip-module.dll'
        $null = Get-XmipModuleDescriptor -Library $missing -ErrorAction SilentlyContinue
    }

    AfterEach {
        $env:XMIP_AUDIT_DIRECTORY = $script:WasReading
        Remove-Item -LiteralPath $script:Read -Recurse -Force -ErrorAction Ignore
    }

    It 'emits each record as the capability read it, with a table view' {
        $records = @(Get-XmipAudit -Program 'Xmip.PowerShell' -Severity 'Error')

        $records.Count | Should-Be 1
        $records[0] | Should-HaveType ([Xmip.Operate.AuditEntry])
        $records[0].Action | Should-Be 'Get-XmipModuleDescriptor'
        $records[0].Phase | Should-Be 'failure'
        $records[0].Properties['errorId'] | Should-BeLikeString 'XmipModuleUnloadable*'
        Get-FormatData -TypeName 'Xmip.Operate.AuditEntry' | Should-NotBeNull
    }

    It 'walks the writer''s audit chain with -Verify and says it whole, in words' {
        $chains = @(Get-XmipAudit -Program 'Xmip.PowerShell' -Verify)

        $chains.Count | Should-Be 1
        $chains[0] | Should-HaveType ([Xmip.Operate.AuditChain])
        $chains[0].Writer | Should-Be 'Xmip.PowerShell'
        $chains[0].Whole | Should-BeTrue -Because $chains[0].Said
        $chains[0].Said | Should-BeLikeString 'OK: *'
    }

    It 'says a write left unfinished apart from the chain, and FAILED once sealed' {
        [string] $file = Join-Path -Path $script:Read -ChildPath 'audit.toml'
        [System.IO.File]::AppendAllText($file, "[[record]]`naudit_id = `"0")

        $open = @(Get-XmipAudit -Program 'Xmip.PowerShell' -Verify)
        $open.Count | Should-Be 2
        $open[0].Whole | Should-BeTrue -Because $open[0].Said
        $open[1] | Should-HaveType ([Xmip.Operate.AuditFragment])
        $open[1].Sealed | Should-BeFalse
        $open[1].Said | Should-BeLikeString 'UNFINISHED: *'

        # Any cmdlet's record is the next append, which seals it.
        $null = Get-XmipModuleDescriptor -Library 'no-such-xmip-module.dll' -ErrorAction SilentlyContinue
        $sealed = @(Get-XmipAudit -Program 'Xmip.PowerShell' -Verify)
        $sealed[0].Whole | Should-BeTrue -Because $sealed[0].Said
        $sealed[1].Sealed | Should-BeTrue
        $sealed[1].Said | Should-BeLikeString 'FAILED: *'
        Get-FormatData -TypeName 'Xmip.Operate.AuditFragment' | Should-NotBeNull
    }

    It 'takes one record by its identifier from the pipeline' {
        $record = Get-XmipAudit -First 1

        ($record | Get-XmipAudit).AuditId | Should-Be $record.AuditId
    }

    It 'pages with -First and -Skip and counts with -IncludeTotalCount' {
        $null = Get-XmipModuleDescriptor -Library 'no-such-xmip-module.dll' -ErrorAction SilentlyContinue

        $page = @(Get-XmipAudit -First 1 -IncludeTotalCount)

        $page.Count | Should-Be 2
        $page[0].ToString() | Should-BeLikeString '*2*'
        @(Get-XmipAudit -Skip 1).Count | Should-Be 1
    }

    It 'reads a [datetime] as the query''s time, and one with no kind as UTC' {
        @(Get-XmipAudit -From (Get-Date).AddHours(1)).Count | Should-Be 0
        @(Get-XmipAudit -From ([datetime] '2026-01-01')).Count | Should-Be 1
        [Xmip.PowerShell.GetXmipAuditCommand]::Moment([datetime] '2026-09-29') |
            Should-Be '2026-09-29T00:00:00.0000000'
    }

    It 'ends with the capability''s REFUSED sentence on a query it does not take' {
        $refusal = { Get-XmipAudit -Severity 'loud' -ErrorAction Stop } |
            Should-Throw

        $refusal.FullyQualifiedErrorId | Should-BeLikeString 'XmipAuditQueryRefused*'
        $refusal.Exception.Message | Should-BeLikeString 'REFUSED*'
        $refusal.Exception.Message | Should-NotBeLikeString '*(Parameter*'
    }
}

Describe 'Get-XmipEventSubscription lists the Event subscriptions, which Invoke-XmipAction acts on' {
    # ADR-0065, amendment 2026-09-29: one cmdlet for the noun, over the
    # surface xmip reads; its actions the type's (ADR-0052, amendment
    # 2026-12-09). A snapshot of the test cluster, never acted on (ADR-0014,
    # amendment 2026-11-13): an action reaches it and is declined in its
    # words. Its first two nodes hold one each; the first does not hear the
    # third.
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'event-subscriptions'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $null = New-Item -ItemType Directory -Path $script:Place
        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            '[[event_subscriptions]]'
            "node = `"$($script:At[0])`""
            'id = 1'
            'subscriber = "operations"'
            'party = "0199a0a0-0000-7000-8000-000000000001"'
            'action = "every Event"'
            'state = "active"'
            'queued = 2'
            '[[event_subscriptions]]'
            "node = `"$($script:At[1])`""
            'id = 2'
            'subscriber = "on-call"'
            'party = "0199a0a0-0000-7000-8000-000000000002"'
            'action = "every Event ending failure"'
            'state = "paused"'
            'queued = 7'
            '[[unheard]]'
            "by = `"$($script:At[0])`""
            "node = `"$($script:At[2])`""
            'since_unix_nanos = 1790000000000000000'
            'why = "connection refused"'
        )
    }

    It 'lists each Event subscription as the record, with a table view' {
        [object[]] $listed = @(Get-XmipEventSubscription -Snapshot $script:Published)

        $listed.Count | Should-Be 2
        $listed[0] | Should-HaveType ([Xmip.Operate.EventSubscriptionRecord])
        # By who the subscriber is: its declared name, on-call before operations.
        [Xmip.Surface.EventSubscriptionQuery]::NodeName($listed[1]) |
            Should-Be $script:Cluster.Nodes[0]
        [Xmip.Surface.EventSubscriptionQuery]::Who($listed[1]) | Should-Be 'operations'
        $listed[1].Party | Should-Be '0199a0a0-0000-7000-8000-000000000001'
        @(Get-XmipEventSubscription -Snapshot $script:Published -Location $script:At[1] |
                Where-Object -Property Paused).Count | Should-Be 1
        (Get-XmipEventSubscription -Snapshot $script:Published -Sort 'queued' -Descending)[0].Id |
            Should-Be 2
        Get-FormatData -TypeName 'Xmip.Operate.EventSubscriptionRecord' |
            Should-NotBeNull
    }

    It 'says a member a node does not hear as a warning, one line, and no record' {
        [hashtable] $listing = @{
            Snapshot        = $script:Published
            WarningVariable = 'unheard'
            WarningAction   = 'SilentlyContinue'
        }
        [object[]] $listed = @(Get-XmipEventSubscription @listing)

        $listed.Count | Should-Be 2
        @($unheard).Count | Should-Be 1
        "$($unheard[0])" |
            Should-Be ("$($script:Cluster.Nodes[0]): not hearing $($script:At[2]) since " +
                '2026-09-21T14:13:20Z: connection refused')
        $listing.Location = $script:At[1]
        $listing.WarningVariable = 'elsewhere'
        $null = Get-XmipEventSubscription @listing
        @($elsewhere).Count | Should-Be 0
    }

    It 'takes no act: its Pause, Resume and Remove are Invoke-XmipAction''s' {
        foreach ($act in @('Pause', 'Resume', 'Remove', 'Who', 'WhatIf')) {
            (Get-Command -Name Get-XmipEventSubscription).Parameters.Keys |
                Should-NotContainCollection $act
        }
        @(Get-XmipEventSubscription -Snapshot $script:Published -Location $script:At[0] -Id 1 |
                Invoke-XmipAction -Snapshot $script:Published -Action 'Pause' -WhatIf -ErrorAction Stop).Count |
                Should-Be 0

        [hashtable] $resuming = @{
            Snapshot    = $script:Published
            Action      = 'Resume'
            Who         = 'alice'
            Confirm     = $false
            ErrorAction = 'Stop'
        }
        $declined = {
            Get-XmipEventSubscription -Snapshot $script:Published -Location $script:At[1] |
                Invoke-XmipAction @resuming
            } | Should-Throw

            # Refused once, up front, in the snapshot's words: nothing is sent.
            $declined.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionDeclined*'
            $declined.Exception.Message |
                Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
        $declined.TargetObject.Target | Should-Be '2'
    }
}

Describe 'Get-XmipSubscription lists the Subscriptions, which Invoke-XmipAction pauses or resumes' {
    # ADR-0013, amendment 2026-09-30: a Subscription picks a published Message
    # up; one cmdlet for the noun, its Pause and Resume the type's actions
    # (ADR-0052, amendment 2026-12-09), and no remove, because the TOML
    # configuration adds and removes a Subscription.
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'subscriptions'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $null = New-Item -ItemType Directory -Path $script:Place

        function Get-Entry {
            param (
                [string] $Node, [string] $Name, [string] $State, [int] $PickedUp, [int] $Held
            )

            '[[subscriptions]]'
            "node = ""$Node"""
            "name = ""$Name"""
            'application = "RoundTrip"'
            "filter = 'message.MessageType == ""$Name""'"
            'destination = "the Send Port ''RoundTripOut''"'
            'file = "RoundTrip.xmip"'
            "configuration = ""[[subscription]] name = '$Name'"""
            "state = ""$State"""
            "by = ""$(($State -eq 'paused') ? 'alice' : '')"""
            "picked_up = $PickedUp"
            "held = $Held"
            'since_unix_nanos = 1790000000000000000'
        }

        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            # The first node routes by two Subscriptions, the second by one.
            Get-Entry -Node $script:At[0] -Name 'structured' -State 'active' -PickedUp 12 -Held 0
            Get-Entry -Node $script:At[0] -Name 'edi' -State 'paused' -PickedUp 3 -Held 9
            Get-Entry -Node $script:At[1] -Name 'flat' -State 'active' -PickedUp 40 -Held 0
        )
    }

    It 'lists each Subscription as the record, drilled and sorted, with a table view' {
        [object[]] $listed = @(Get-XmipSubscription -Snapshot $script:Published)

        $listed.Count | Should-Be 3
        $listed[0] | Should-HaveType ([Xmip.Operate.SubscriptionRecord])
        # By name when no column is named: edi, flat, structured.
        $listed.Name | Should-BeCollection @('edi', 'flat', 'structured')
        $listed[0].Held | Should-Be 9
        $listed[0].By | Should-Be 'alice'
        [Xmip.Surface.SubscriptionQuery]::NodeName($listed[1]) |
            Should-Be $script:Cluster.Nodes[1]
        @(Get-XmipSubscription -Snapshot $script:Published -Location $script:At[0]).
        Count | Should-Be 2
        (Get-XmipSubscription -Snapshot $script:Published -Pattern '*/subscription/fl*').Name |
            Should-Be 'flat'
        (Get-XmipSubscription -Snapshot $script:Published -Sort 'picked-up' -Descending)[0].Name |
            Should-Be 'flat'
        Get-FormatData -TypeName 'Xmip.Operate.SubscriptionRecord' |
            Should-NotBeNull
    }

    It 'has no act and no remove: the TOML configuration adds and removes a Subscription' {
        foreach ($act in @('Pause', 'Resume', 'Remove', 'Who', 'WhatIf')) {
            (Get-Command -Name Get-XmipSubscription).Parameters.Keys | Should-NotContainCollection $act
        }
        [Xmip.Operate.SubscriptionRecord]::Configured |
            Should-BeLikeString 'A Subscription is added and removed*'
    }

    It 'pauses a listed one by Invoke-XmipAction, honors -WhatIf, and a snapshot declines it' {
        @(Get-XmipSubscription -Snapshot $script:Published -Location $script:At[0] -Name 'structured' |
                Invoke-XmipAction -Snapshot $script:Published -Action 'Pause' -WhatIf -ErrorAction Stop).Count |
                Should-Be 0

        [hashtable] $pausing = @{
            Snapshot    = $script:Published
            Action      = 'Pause'
            Who         = 'alice'
            Confirm     = $false
            ErrorAction = 'Stop'
        }
        $declined = {
            Get-XmipSubscription -Snapshot $script:Published -Location $script:At[1] |
                Invoke-XmipAction @pausing
            } | Should-Throw

            # Found, by its Node and Name, and refused once, up front, in the
            # snapshot's words: nothing is sent.
            $declined.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionDeclined*'
            $declined.Exception.Message |
                Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
        $declined.TargetObject.Target | Should-Be 'flat'
    }

    It 'grays a Pause of a paused Subscription, said why, and asks nothing' {
        [hashtable] $asking = @{
            Snapshot      = $script:Published
            Action        = 'Pause'
            WhatIf        = $true
            ErrorAction   = 'Stop'
            WarningAction = 'SilentlyContinue'
        }
        $grayed = {
            Get-XmipSubscription -Snapshot $script:Published -Name 'edi' | Invoke-XmipAction @asking
        } | Should-Throw

        $grayed.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionGrayed*'
        $grayed.Exception.Message | Should-NotBeEmptyString
        $grayed.TargetObject.Target | Should-Be 'edi'
    }
}

Describe 'Get-XmipDeadMessage lists and opens the Dead Message Queues' {
    # ADR-0052, amendment 2026-10-01: an accepted Message no Subscription
    # matched; one cmdlet for the noun, and its Replay the Message type's
    # action, taken by Invoke-XmipAction (amendment 2026-12-09).
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'dead'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $null = New-Item -ItemType Directory -Path $script:Place

        function Get-Entry {
            param ([string] $Node, [string] $Message, [int] $Sequence, [string[]] $Rest)

            '[[dead_messages]]'
            "node = ""$Node"""
            "message = ""$Message"""
            "sequence = $Sequence"
            'location = "orders"'
            "received_unix_nanos = $($Sequence * 1000000000)"
            $Rest
        }

        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            # The first node's queue keeps two Messages, the second's one.
            Get-Entry -Node $script:At[0] -Message 'm-1' -Sequence 1 -Rest @(
                'declines = [["structured", "no MessageType"]]')
            Get-Entry -Node $script:At[0] -Message 'm-2' -Sequence 2 -Rest @(
                'validation = [["schema", "valid"]]'
                'promoted = [["MessageType", "Invoice"]]'
                'declines = [["structured", "MessageType is Invoice"], ["edi", "paused"]]')
            Get-Entry -Node $script:At[1] -Message 'm-3' -Sequence 1 -Rest @()
        )
    }

    It 'lists each entry as the record, drilled and sorted, with a table and a list view' {
        [object[]] $listed = @(Get-XmipDeadMessage -Snapshot $script:Published)

        $listed.Count | Should-Be 3
        $listed[0] | Should-HaveType ([Xmip.Operate.XmipDeadMessageRecord])
        # The oldest first when no column is named.
        $listed.Message | Should-BeCollection @('m-1', 'm-3', 'm-2')
        [Xmip.Surface.XmipDeadMessageQuery]::NodeName($listed[1]) |
            Should-Be $script:Cluster.Nodes[1]
        @(Get-XmipDeadMessage -Snapshot $script:Published -Location $script:At[0]).
        Count | Should-Be 2
        (Get-XmipDeadMessage -Snapshot $script:Published -Pattern '*/dead-message/m-3').
        Message | Should-Be 'm-3'
        (Get-XmipDeadMessage -Snapshot $script:Published -Sort 'declines' -Descending)[0].
        Message | Should-Be 'm-2'
        # A table to list and a list to open one.
        @((Get-FormatData -TypeName 'Xmip.Operate.XmipDeadMessageRecord').
            FormatViewDefinition).Count | Should-Be 2
    }

    It 'opens one Message with its gate verdicts, promoted properties and declines' {
        $one = Get-XmipDeadMessage -Snapshot $script:Published -Location $script:At[0] -Message 'm-2'

        $one.Validation[0].Key | Should-Be 'schema'
        $one.Promoted[0].Value | Should-Be 'Invoice'
        $one.Declines.Key | Should-BeCollection @('structured', 'edi')
        # Opened by default, as xmip dead-messages --message shows it: its
        # own type name chooses the list, and a listing stays a table.
        $one.PSObject.TypeNames[0] | Should-BeString -CaseSensitive 'Xmip.Operate.XmipDeadMessageRecord#Opened'
        ($one | Out-String) | Should-BeLikeString '*edi: paused*'
        ($one | Out-String) | Should-BeLikeString '*GateVerdicts*'
        (Get-XmipDeadMessage -Snapshot $script:Published -Location $script:At[0] |
            Out-String) | Should-NotBeLikeString '*GateVerdicts*'
    }

    It 'takes no act: a Message''s Replay is Invoke-XmipAction''s, and -WhatIf is honored' {
        foreach ($act in @('Replay', 'Pause', 'Who', 'WhatIf')) {
            (Get-Command -Name Get-XmipDeadMessage).Parameters.Keys | Should-NotContainCollection $act
        }
        @(Get-XmipDeadMessage -Snapshot $script:Published -Location $script:At[0] -Message 'm-2' |
                Invoke-XmipAction -Snapshot $script:Published -Action 'Replay' -WhatIf -ErrorAction Stop).Count |
                Should-Be 0
    }

    It 'replays a listed entry from the pipeline by its Node and Message' {
        [hashtable] $replaying = @{
            Snapshot    = $script:Published
            Action      = 'Replay'
            Who         = 'alice'
            Confirm     = $false
            ErrorAction = 'Stop'
        }
        $declined = {
            Get-XmipDeadMessage -Snapshot $script:Published -Location $script:At[1] |
                Invoke-XmipAction @replaying
            } | Should-Throw

            # Found, and refused once, up front, in the snapshot's words: nothing
            # is sent.
            $declined.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionDeclined*'
            $declined.Exception.Message |
                Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
        $declined.TargetObject.Node | Should-Be $script:At[1]
        $declined.TargetObject.Target | Should-Be 'm-3'
    }
}

Describe 'Get-XmipInstance lists the Instances of each Work Process and opens one' {
    # runtime-model.md section 22; ADR-0066, amendment 2026-11-25: one cmdlet
    # for the noun; an Instance takes no act, a Message that failed at its
    # Work Process is a Journey, resumed or dismissed by Invoke-XmipAction.
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'instances'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $null = New-Item -ItemType Directory -Path $script:Place

        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            '[[work_process_instances]]'
            "node = `"$($script:At[0])`""
            'work_process = "Order in parts"'
            'failed_count = 1'
            '[[work_process_instances.instances]]'
            'instance = "i-1"'
            'state = "waiting"'
            'waits_for = "message or time"'
            'until_unix_nanos = 9000000000'
            'correlations = [["Order", "A-1001"]]'
            'values = [["Ordered", "3"], ["Delivered", "1"]]'
            'updated_unix_nanos = 5000000000'
            'started_unix_nanos = 1000000000'
            '[[work_process_instances.instances.history]]'
            'at_unix_nanos = 1000000000'
            'what = "started"'
            'message = "m-1"'
            'journey = "j-0"'
            '[[work_process_instances.instances.path]]'
            'step = "received"'
            "node = `"$($script:At[0])`""
            'definition = "OrdersIn"'
            'port = "Orders"'
            'message = "m-1"'
            'at_unix_nanos = 900000000'
            '[[work_process_instances.instances.path]]'
            'step = "work-processed"'
            "node = `"$($script:At[0])`""
            'definition = "Order in parts"'
            'message = "m-1"'
            'journey = "j-0"'
            'at_unix_nanos = 1000000000'
            '[[work_process_instances.instances]]'
            'instance = "i-2"'
            'state = "failed"'
            'code = "offline"'
            'reason = "the unit cannot reach its stock"'
            'failed_by = "j-1"'
            'updated_unix_nanos = 4000000000'
            'started_unix_nanos = 3000000000'
            'stopped_unix_nanos = 4000000000'
            '[[work_process_instances.failed]]'
            'journey = "j-1"'
            'sequence = 7'
            'reason = "Order in parts threw offline"'
            '[[work_process_instances]]'
            "node = `"$($script:At[1])`""
            'work_process = "Returns"'
            'failed_count = 0'
            '[[work_process_instances]]'
            "node = `"$($script:At[0])`""
            'kind = "receive-location"'
            'work_process = "OrdersIn"'
            'port = "Orders"'
            '[[work_process_instances.instances]]'
            'instance = "m-1"'
            'state = "completed"'
            'started_unix_nanos = 900000000'
            'stopped_unix_nanos = 900000000'
        )
    }

    It 'lists each Instance as the record, by Work Process and where, with two views' {
        [object[]] $listed = @(Get-XmipInstance -Snapshot $script:Published)

        $listed.Count | Should-Be 3
        $listed[0] | Should-HaveType ([Xmip.Operate.WorkProcessInstanceRecord])
        $listed.Instance |
            Should-BeCollection @('i-2', 'i-1', 'm-1') -Because 'newest started first'
        # Each named by its complete Xmip URI, a Receive Location's beneath its
        # Port (ADR-0066, amendment 2026-12-09).
        [string] $ordersIn = "$($script:At[0])/ReceivePort/Orders/ReceiveLocation/OrdersIn"
        $listed[2].Uri | Should-BeString -CaseSensitive "$ordersIn/Instance/m-1"
        [string] $order = "$($script:At[0])/WorkProcess/Order%20in%20parts"
        $listed[1].Uri | Should-BeString -CaseSensitive "$order/Instance/i-1"
        ([string[]] $listed[1].UriSteps.Kind) |
            Should-BeCollection @('cluster', 'node', 'WorkProcess', 'Instance')
        $listed[1].UriSteps[2].Title |
            Should-BeLikeString 'The Work Process Order in parts, by its*'
        # Each step a -Location choosing every Instance at or beneath it.
        @(Get-XmipInstance -Snapshot $script:Published -Location $order).Instance |
            Should-BeCollection @('i-2', 'i-1')
        [string] $orders = "$($script:At[0])/ReceivePort/Orders"
        @(Get-XmipInstance -Snapshot $script:Published -Location $orders).Instance |
            Should-BeCollection @('m-1')
        ($listed | Format-Table | Out-String -Width 300) |
            Should-BeLikeString "*$order/Instance/i-2*"
        $listed[1].Values[1].Value | Should-Be '1'
        @(Get-XmipInstance -Snapshot $script:Published -WorkProcess 'Returns').Count |
            Should-Be 0
        @(Get-XmipInstance -Snapshot $script:Published -Location $script:At[1]).Count |
            Should-Be 0
        @(Get-XmipInstance -Snapshot $script:Published -Kind 'receive-location').Instance |
            Should-BeCollection @('m-1')
        @(Get-XmipInstance -Snapshot $script:Published -Kind 'work-process').Instance |
            Should-BeCollection @('i-2', 'i-1')
        { Get-XmipInstance -Snapshot $script:Published -Kind 'dead' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage "*'dead' is no kind of Instance*"
        @((Get-FormatData -TypeName 'Xmip.Operate.WorkProcessInstanceRecord').
            FormatViewDefinition).Count | Should-Be 2
    }

    It 'lists newest started first, or as -Sort and -Order ask, the identifier last' {
        # ADR-0066, amendment 2026-12-08; the owner: "The instances, sorted by
        # id does not help".
        [hashtable] $process = @{ Snapshot = $script:Published; Kind = 'work-process' }
        @(Get-XmipInstance @process -Sort 'started' -Order 'ascending').
        Instance | Should-BeCollection @('i-1', 'i-2')
        @(Get-XmipInstance @process -Sort 'state').Instance |
            Should-BeCollection @('i-2', 'i-1') -Because 'failed before waiting'
        @(Get-XmipInstance @process -Sort 'name').Instance |
            Should-BeCollection @('i-1', 'i-2') -Because 'one Work Process: the identifier breaks the tie'
        @(Get-XmipInstance -Snapshot $script:Published -Sort 'name').Instance |
            Should-BeCollection @('m-1', 'i-1', 'i-2') -Because 'Receive Location before Work Process'
        $failed = Get-XmipInstance -Snapshot $script:Published -Instance 'i-2'
        $failed.DurationSaid | Should-BeString -CaseSensitive '1s'
        ($failed | Format-Table | Out-String -Width 200) |
            Should-BeLikeString '*1970-01-01 00:00:03*1s*'

        $refusal = {
            Get-XmipInstance -Snapshot $script:Published -Sort 'turns' -ErrorAction Stop
        } | Should-Throw
        $refusal.FullyQualifiedErrorId | Should-BeLikeString 'XmipInstanceQueryRefused*'
        $refusal.Exception.Message | Should-BeLikeString "*'turns' is no column*"
    }

    It 'opens one Instance with its values and its history of Messages' {
        $one = Get-XmipInstance -Snapshot $script:Published -Instance 'i-1'

        $one.Correlations[0].Value | Should-Be 'A-1001'
        $one.History[0].What | Should-Be 'started'
        # Opened by default, as xmip instances --instance shows it.
        $one.PSObject.TypeNames[0] |
            Should-BeString -CaseSensitive 'Xmip.Operate.WorkProcessInstanceRecord#Opened'
        ($one | Out-String) | Should-BeLikeString '*Delivered = 1*'
        ($one | Out-String) | Should-BeLikeString '*History*started*'
        # Where its Messages went, node by node, each step in words (ADR-0066,
        # amendment 2026-12-09).
        [string] $name = ($script:At[0] -split '/')[-1]
        $one.PathShown | Should-BeString -CaseSensitive "$name › $name"
        $one.PathTitle | Should-BeString -CaseSensitive (
            "received at OrdersIn on $name › work-processed by Order in parts on $name")
        ([string[]] $one.Path.Step) | Should-BeCollection @('received', 'work-processed')
        # Each hop names the Definition that took it on its node, a -Location.
        [string] $ordersIn = "$($script:At[0])/ReceivePort/Orders/ReceiveLocation/OrdersIn"
        [string] $order = "$($script:At[0])/WorkProcess/Order%20in%20parts"
        ([string[]] $one.Path.Uri) | Should-BeCollection @($ordersIn, $order)
        ($one | Format-List | Out-String -Width 300) |
            Should-BeLikeString "*$($order): The Work Process Order in parts*"
        ($one | Format-List | Out-String -Width 200) |
            Should-BeLikeString "*work-processed by Order in parts on $name*"

        $refusal = {
            Get-XmipInstance -Snapshot $script:Published -Instance 'none' -ErrorAction Stop
        } | Should-Throw
        $refusal.FullyQualifiedErrorId | Should-BeLikeString 'XmipInstanceNotFound*'
    }

    It 'lists the Messages that failed in a queue, each a Journey' {
        [object[]] $failed = @(Get-XmipInstance -Snapshot $script:Published -FailedMessage)

        $failed.Journey | Should-BeCollection @('j-1')
        $failed[0] | Should-HaveType ([Xmip.Operate.XmipFailedMessageRecord])
        $failed[0].Target | Should-Be 'j-1'
        $failed[0].TypeNumber | Should-Be ([Xmip.Operate.ObjectTypeNumber]::Journey)
        (Get-Command -Name Get-XmipInstance).Parameters.Keys | Should-NotContainCollection 'Retry'
    }

    It 'pipes a failed Message into Invoke-XmipAction, which takes its Node and Journey' {
        $piped = {
            Get-XmipInstance -Snapshot $script:Published -FailedMessage |
                Invoke-XmipAction -Snapshot $script:Published -Action 'Dismiss' -Confirm:$false -ErrorAction Stop
            } | Should-Throw
            $piped.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionDeclined*'
            $piped.Exception.Message |
                Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
        $piped.TargetObject.Node | Should-Be $script:At[0]
        $piped.TargetObject.Target | Should-Be 'j-1'
    }
}

Describe 'Get-XmipScope lists the Messages that failed, which Invoke-XmipAction acts on' {
    # runtime-model.md section 13: a Send Port's row says the last Message
    # that failed there; a failed Message is a Journey, and its Resume and
    # Dismiss are that type's actions (ADR-0052, amendment 2026-12-09), taken
    # by Invoke-XmipAction on what the scope's cmdlet lists.
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'message'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $script:Sending = "$($script:Cluster.Scope)/node/$($script:Sender)"
        $script:Port = "$($script:Sending)/SendPort/invoices"
        $null = New-Item -ItemType Directory -Path $script:Place

        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            ''
            '[[failed_messages]]'
            "node = `"$($script:Sending)`""
            'send_port = "invoices"'
            'count = 2'
            ''
            '[[failed_messages.messages]]'
            'journey = "j-1"'
            'sequence = 3'
            'reason = "invoices: the far end refused it"'
            ''
            '[[failed_messages.messages]]'
            'journey = "j-2"'
            'sequence = 7'
            'reason = "invoices: refused again"'
        )
    }

    It 'lists every Message that failed at a scope, paged by -Offset and -Limit' {
        $failed = @(Get-XmipScope -Snapshot $script:Published -Scope $script:Sending -FailedMessage)

        $failed.Count | Should-Be 2
        $failed[0] | Should-HaveType ([Xmip.Operate.XmipFailedMessageRecord])
        $failed[0].Journey | Should-Be 'j-1'
        $failed[0].SendPort | Should-Be 'invoices'
        $failed[0].Reason | Should-Be 'invoices: the far end refused it'

        $paged = @(Get-XmipScope -Snapshot $script:Published -Scope $script:Port -FailedMessage -Offset 4 -Limit 1)
        $paged.Journey | Should-BeCollection @('j-2')
        Get-FormatData -TypeName 'Xmip.Operate.XmipFailedMessageRecord' |
            Should-NotBeNull
    }

    It 'says NOT LISTED and FAILED as non-terminating errors, in the words xmip says' {
        # A surface that cannot list them, and one that asked and was not
        # answered: the error Get-XmipScope -FailedMessage writes for each.
        $notListed = [Xmip.PowerShell.FailedMessageError]::Of(
            [Xmip.Operate.XmipFailedMessageList]::Unlisted, $script:Port, 'REMOTE — lost')
        $notListed.FullyQualifiedErrorId | Should-Be 'XmipFailedMessagesNotListed'
        $notListed.CategoryInfo.Category | Should-Be 'ResourceUnavailable'
        $notListed.Exception.Message | Should-Be (
            'NOT LISTED: REMOTE — lost cannot list the Messages that failed, so whether any ' +
            "wait at or beneath $($script:Port) is not known — not that none do.")

        $failed = [Xmip.PowerShell.FailedMessageError]::Of(
            [Xmip.Operate.XmipFailedMessageList]::Unanswered('Xmip Storage is not open'),
            $script:Port, 'LOCAL')
        $failed.FullyQualifiedErrorId | Should-Be 'XmipFailedMessagesUnanswered'
        $failed.CategoryInfo.Category | Should-Be 'ReadError'
        $failed.Exception.Message | Should-Be 'FAILED: Xmip Storage is not open'

        # An answer is no error, none failing among them: no object, and nothing said.
        [Xmip.PowerShell.FailedMessageError]::Of(
            [Xmip.Operate.XmipFailedMessageList]::new(
                [Xmip.Operate.XmipFailedMessagePort[]]@(), $true, ''),
            $script:Port, 'SNAPSHOT') |
            Should-BeNull
        [object[]] $none = @()
        [string] $nothing = "$($script:Sending)/SendPort/nothing"
        $quiet = @(Get-XmipScope -Snapshot $script:Published -Scope $nothing -FailedMessage -ErrorVariable none)
        $quiet.Count | Should-Be 0
        $none.Count | Should-Be 0
    }

    It 'takes no act: a failed Message''s Resume and Dismiss are Invoke-XmipAction''s' {
        foreach ($act in @('Journey', 'Retry', 'Resume', 'Dismiss', 'Who', 'WhatIf')) {
            (Get-Command -Name Get-XmipScope).Parameters.Keys | Should-NotContainCollection $act
        }
        @(Get-XmipScope -Snapshot $script:Published -Scope $script:Sending -FailedMessage |
                Invoke-XmipAction -Snapshot $script:Published -Action 'Resume' -WhatIf -ErrorAction Stop).Count |
                Should-Be 0

        foreach ($action in @('Resume', 'Dismiss')) {
            [hashtable] $acting = @{
                Snapshot    = $script:Published
                Action      = $action
                Who         = 'alice'
                Confirm     = $false
                ErrorAction = 'Stop'
            }
            $declined = {
                Get-XmipScope -Snapshot $script:Published -Scope $script:Port -FailedMessage |
                    Invoke-XmipAction @acting
                } | Should-Throw

                # Refused once, up front, in the snapshot's words: nothing is sent.
                $declined.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionDeclined*'
                $declined.Exception.Message |
                    Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
            $declined.TargetObject.Target | Should-BeCollection @('j-1', 'j-2')
        }
    }
}

Describe 'Invoke-XmipAction takes the action of the type of what is piped in' {
    # ADR-0052, amendment 2026-12-09: an action belongs to the type of an
    # object; the cmdlets that list only find objects, and this one cmdlet
    # takes any type's action, by its name, on what they found. A snapshot
    # declines every action in its words (ADR-0014, amendment 2026-11-13).
    BeforeAll {
        $script:Place = Join-Path -Path $TestDrive -ChildPath 'actions'
        $script:Published =
        Join-Path -Path $script:Place -ChildPath "$($script:Cluster.Name)-snapshot.xmip"
        $null = New-Item -ItemType Directory -Path $script:Place
        Set-Content -LiteralPath $script:Published -Value @(
            "node = `"$($script:Cluster.Scope)`""
            '[[dead_messages]]'
            "node = `"$($script:At[0])`""
            'message = "m-1"'
            'sequence = 1'
            'location = "orders"'
            'received_unix_nanos = 1000000000'
            '[[subscriptions]]'
            "node = `"$($script:At[1])`""
            'name = "flat"'
            'state = "active"'
        )
    }

    It 'is the one cmdlet that acts, and asks first: its impact is High' {
        $command = Get-Command -Name Invoke-XmipAction
        $command.Parameters.Keys | Should-ContainCollection 'WhatIf'
        $command.Parameters.Keys | Should-ContainCollection 'Confirm'
        $command.ImplementingType.GetCustomAttributes(
            [System.Management.Automation.CmdletAttribute], $false)[0].ConfirmImpact |
            Should-Be 'High'
        $command.OutputType.Type | Should-ContainCollection ([Xmip.Surface.ObjectActed])
        Get-FormatData -TypeName 'Xmip.Surface.ObjectActed' | Should-NotBeNull

        foreach ($name in @(
                'Get-XmipDeadMessage', 'Get-XmipScope', 'Get-XmipInstance',
                'Get-XmipSubscription', 'Get-XmipEventSubscription')) {
            (Get-Command -Name $name).Parameters.Keys |
                Should-NotContainCollection 'WhatIf' -Because "$name only finds objects"
        }
    }

    It 'says first, under -WhatIf as well, that a snapshot declines every act, in its words' {
        # The demo of 2026-12-09 found acts offered over a snapshot that it
        # only declines. The surface says so before -WhatIf or -Confirm
        # offers one, read from what it takes, never its kind
        # (IOperatorSurface.Declines).
        [hashtable] $asking = @{
            Snapshot        = $script:Published
            Action          = 'Pause'
            WhatIf          = $true
            ErrorAction     = 'Stop'
            WarningAction   = 'SilentlyContinue'
            WarningVariable = 'said'
        }
        @(Get-XmipSubscription -Snapshot $script:Published | Invoke-XmipAction @asking).Count | Should-Be 0
        @($said | ForEach-Object { $_.Message }) |
            Should-BeCollection @([Xmip.Surface.SnapshotOperator]::NotActed)
    }

    It 'over a snapshot refuses once, up front, in its words, asks nothing and sends nothing' {
        # -Confirm:$false as well (ADR-0052, amendment 2026-12-09): one
        # refusal for every object piped in, each type still said apart where
        # the action is none of its own, and no object out for what would
        # have been asked.
        [object[]] $found = @(
            Get-XmipSubscription -Snapshot $script:Published
            Get-XmipDeadMessage -Snapshot $script:Published)

        [hashtable] $pausing = @{
            Snapshot      = $script:Published
            Action        = 'Pause'
            Confirm       = $false
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'refused'
        }
        [object[]] $acted = @($found | Invoke-XmipAction @pausing)

        @($refused | ForEach-Object { $_.FullyQualifiedErrorId -replace ',.*$' }) |
            Should-BeCollection @('XmipActionDeclined', 'XmipActionUndeclared')
        "$($refused[0].Exception.Message)" |
            Should-Be "REFUSED: $([Xmip.Surface.SnapshotOperator]::NotActed)"
        $refused[0].TargetObject.Target | Should-BeCollection @('flat', 'm-1')
        $acted.Count | Should-Be 1
        $acted[0] | Should-HaveType ([Xmip.Surface.ObjectActed])
        $acted[0].Target | Should-Be 'm-1'
        $acted[0].Outcome | Should-Be 'Refused'
        $acted[0].Said | Should-BeLikeString "REFUSED: 'Pause' is no action of *"
    }

    It 'refuses Retry, which no type declares: a failed Message is resumed' {
        $journey = [Xmip.Operate.XmipFailedMessageRecord]::new(
            $script:At[0], 'invoices', 'j-1', 0, 'the far end refused it')

        # Under -WhatIf, so the snapshot's own refusal does not come first.
        [hashtable] $retrying = @{
            Snapshot      = $script:Published
            Action        = 'Retry'
            WhatIf        = $true
            ErrorAction   = 'Stop'
            WarningAction = 'SilentlyContinue'
        }
        $refusal = { $journey | Invoke-XmipAction @retrying } | Should-Throw

        $refusal.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionUndeclared*'
        $refusal.Exception.Message | Should-BeLikeString '*Resume*'
    }

    It 'refuses what no action belongs to, in words' {
        $refusal = {
            'text' | Invoke-XmipAction -Snapshot $script:Published -Action 'Pause' -ErrorAction Stop
        } | Should-Throw

        $refusal.FullyQualifiedErrorId | Should-BeLikeString 'XmipActionNoObject*'
        $refusal.Exception.Message | Should-BeLikeString 'REFUSED: String is no object*'
    }

    It 'offers every declared action on Tab, read from the runtime' {
        [object[]] $offered = @([Xmip.PowerShell.ActionWords]::new().CompleteArgument(
                'Invoke-XmipAction', 'Action', 're', $null, $null))

        $offered.CompletionText | Should-ContainCollection 'replay'
        $offered.CompletionText | Should-ContainCollection 'resume'
        $offered.CompletionText | Should-NotContainCollection 'retry'
    }
}

Describe 'New-XmipCertificate makes and signs a person''s certificate' {
    # ADR-0034, amendment 2026-10-15: the key and request made, the request
    # signed by the authority a node's slice names in [provision.operator],
    # the slice read as its trust admits it (ADR-0031, amendment 2026-11-19);
    # the rules are the runtime's, tested in Rust where they are written.
    BeforeAll {
        [string] $script:Place = Join-Path -Path $TestDrive -ChildPath 'certificate'
        [string] $kept = Join-Path -Path $script:Place -ChildPath 'authority'
        $null = New-Item -ItemType Directory -Path $kept -Force
        $key = [System.Security.Cryptography.ECDsa]::Create(
            [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $root = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
            'CN=pester authority', $key, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
        $root.CertificateExtensions.Add(
            [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new(
                $true, $false, 0, $true))
        $authority = $root.CreateSelfSigned(
            [DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]::UtcNow.AddDays(1))
        [string] $certificate = Join-Path -Path $kept -ChildPath 'authority.pem'
        Set-Content -LiteralPath $certificate -Value $authority.ExportCertificatePem()
        [string] $private = Join-Path -Path $kept -ChildPath 'authority.key'
        Set-Content -LiteralPath $private -Value $key.ExportPkcs8PrivateKeyPem()
        # The node's slice, signed by that authority through
        # xmip_cluster_signed_slice_v1, as a cluster's file declares it.
        [string] $cluster = "[service]`nname = `"n`"`n`n[nodes.d.provision.operator]`n" +
        "authority = `"authority`"`n"
        [string] $answer = ''
        [string] $refusal = ''
        $sliced = [Xmip.Surface.RuntimeLibrary]::Rules.Design.TrySignedSlice(
            $cluster, 'd', 'c', $kept, [ref] $answer, [ref] $refusal)
        $sliced | Should-BeTrue -Because $refusal
        [string] $script:Configuration = Join-Path -Path $script:Place -ChildPath 'node.xmip'
        Set-Content -LiteralPath $script:Configuration -NoNewline -Value (
            $answer | ConvertFrom-Json).text
    }

    It 'refuses a slice edited by hand' {
        [string] $phone = Join-Path -Path $script:Place -ChildPath 'edited-phone'
        $made = New-XmipCertificate -Operator 'alice@example.org' -Path $phone -Confirm:$false
        [string] $edited = Join-Path -Path $script:Place -ChildPath 'edited.xmip'
        Set-Content -LiteralPath $edited -NoNewline -Value (
            (Get-Content -LiteralPath $script:Configuration -Raw).Replace(
                'authority = "authority"', "authority = `"authority`"`nlifetime = `"876000h`""))

        [string] $signedAt = Join-Path -Path $phone -ChildPath 'operator.pem'
        $refused = {
            $made | New-XmipCertificate -Configuration $edited -Path $signedAt -Confirm:$false -ErrorAction Stop
        } | Should-Throw
        $refused.FullyQualifiedErrorId | Should-BeLikeString 'XmipCertificateRefused*'
        $refused.Exception.Message | Should-BeLikeString '*changed after it was signed*'
    }

    It 'makes a key and a request, and signs it piped by its Request' {
        [string] $phone = Join-Path -Path $script:Place -ChildPath 'phone'
        [string] $chain = Join-Path -Path $phone -ChildPath 'operator.pem'
        $made = New-XmipCertificate -Operator 'alice@example.org' -Path $phone -Confirm:$false

        $made | Should-HaveType ([Xmip.Surface.OperatorRequested])
        $made.Ok | Should-BeTrue
        Test-Path -LiteralPath $made.Key | Should-BeTrue

        $signed = $made |
            New-XmipCertificate -Configuration $script:Configuration -Path $chain -Confirm:$false
        $signed | Should-HaveType ([Xmip.Surface.OperatorSigned])
        $signed.Written | Should-Be $chain
        $leaf = [System.Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem(
            (Get-Content -LiteralPath $chain -Raw))
        $leaf.Subject | Should-Be 'CN=alice@example.org'
    }

    It 'refuses in the runtime''s words, and overwrites nothing' {
        [string] $other = Join-Path -Path $script:Place -ChildPath 'other'
        $named = {
            New-XmipCertificate -Operator 'CN=alice' -Path $other -Confirm:$false -ErrorAction Stop
        } | Should-Throw
        $named.FullyQualifiedErrorId | Should-BeLikeString 'XmipCertificateRefused*'
        $named.Exception.Message | Should-BeLikeString 'REFUSED*'

        [string] $phone = Join-Path -Path $script:Place -ChildPath 'phone'
        $again = {
            New-XmipCertificate -Operator 'alice@example.org' -Path $phone -Confirm:$false -ErrorAction Stop
        } | Should-Throw
        $again.Exception.Message | Should-BeLikeString '*nothing is overwritten*'

        [string] $chain = Join-Path -Path $phone -ChildPath 'operator.pem'
        [string] $kept = Get-Content -LiteralPath $chain -Raw
        [hashtable] $signing = @{
            Request       = Join-Path -Path $phone -ChildPath 'operator.csr'
            Configuration = $script:Configuration
            Path          = $chain
            Confirm       = $false
            ErrorAction   = 'Stop'
        }
        $over = { New-XmipCertificate @signing } | Should-Throw
        $over.Exception.Message | Should-BeLikeString '*nothing is overwritten*'
        Get-Content -LiteralPath $chain -Raw | Should-Be $kept
    }

    It 'makes nothing under -WhatIf' {
        [string] $none = Join-Path -Path $script:Place -ChildPath 'none'
        New-XmipCertificate -Operator 'bob' -Path $none -WhatIf
        Test-Path -LiteralPath $none | Should-BeFalse
    }

    # ADR-0015, amendment 2026-10-21: a node put on a machine of its own is
    # issued its key and certificate from the cluster's authority.
    It 'issues a node its key, certificate and anchors from the cluster''s authority' {
        [string] $folder = Join-Path -Path $script:Place -ChildPath 'node'
        [hashtable] $issue = @{
            Node      = $script:Receiver
            Cluster   = $script:Cluster.Name
            Authority = Join-Path -Path $script:Place -ChildPath 'cluster-authority'
            Name      = "$script:Receiver.example"
            Path      = $folder
            Confirm   = $false
        }
        $issued = New-XmipCertificate @issue

        $issued | Should-HaveType ([Xmip.Surface.NodeCertified])
        $issued.Ok | Should-BeTrue
        $issued.Certificate | Should-Be (Join-Path -Path $folder -ChildPath 'node.pem')
        Test-Path -LiteralPath $issued.Anchors | Should-BeTrue
        $leaf = [System.Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem(
            (Get-Content -LiteralPath $issued.Certificate -Raw))
        $leaf.Subject | Should-Be "CN=$script:Receiver"
    }

    # ADR-0034, amendment 2026-10-22: a node no network reaches the
    # authority from makes its request, carried to the authority, signed
    # there, carried back and imported; the authority read, revoked from,
    # exported and backed up.
    It 'carries a node''s certificate across an air gap and acts on the authority' {
        [string] $authority = Join-Path -Path $script:Place -ChildPath 'gap-authority'
        [string] $tls = Join-Path -Path $script:Place -ChildPath 'gap-node'
        [string] $carried = Join-Path -Path $script:Place -ChildPath 'gap.pem'
        [hashtable] $setting = @{
            Authority = $authority
            Cluster   = $script:Cluster.Name
            Publish   = 'http://ca.example:8080'
            Confirm   = $false
        }
        $set = New-XmipCertificate @setting
        $set | Should-HaveType ([Xmip.Surface.AuthorityState])
        $set.Published | Should-Be 'http://ca.example:8080'

        $asked = New-XmipCertificate -Node $script:Receiver -Name "$script:Receiver.example" -Path $tls -Confirm:$false
        $asked | Should-HaveType ([Xmip.Surface.CarriedRequest])
        $signed = $asked | New-XmipCertificate -Authority $authority -Path $carried -Name $asked.Names -Confirm:$false
        $signed | Should-HaveType ([Xmip.Surface.CarriedSigned])
        $imported = New-XmipCertificate -Import $carried -Path $tls -Confirm:$false
        $imported.AnchorTaken | Should-BeTrue
        $imported.AnchorFingerprint | Should-Be $set.Fingerprint

        (Get-XmipCertificate -Path $imported.Certificate).Standing | Should-Be 'current'
        $revoked = Get-XmipCertificate -Authority $authority |
            Select-Object -ExpandProperty Issued |
            Where-Object -Property Serial -EQ -Value $signed.Serial |
            Get-XmipCertificate -Authority $authority -Revoke -Reason keyCompromise -Confirm:$false
        $revoked.Standing | Should-Be 'revoked'
        (Get-XmipCertificate -Authority $authority).Revoked | Should-Be 1

        [string] $anchor = Join-Path -Path $script:Place -ChildPath 'gap-authority.cer'
        (Get-XmipCertificate -Authority $authority -Export $anchor -Format Der -Confirm:$false).Written |
            Should-Be $anchor
        [string] $copy = Join-Path -Path $script:Place -ChildPath 'gap-backup'
        (Get-XmipCertificate -Authority $authority -Backup $copy -Confirm:$false).Ok |
            Should-BeTrue
        (Get-XmipCertificate -Authority $copy).Fingerprint | Should-Be $set.Fingerprint

        $again = {
            New-XmipCertificate -Import $carried -Path $tls -Confirm:$false -ErrorAction Stop
        } | Should-Throw
        $again.Exception.Message | Should-BeLikeString '*no request is waiting*'
    }
}

Describe 'Get-XmipDatabaseScript writes the upgrade between two schema versions' {
    # Open problem 41; ADR-0015, amendment 2026-10-20. Until the first release
    # the schema is version 1, so every upgrade is none and refused in the
    # runtime's words; what an upgrade writes is xmip-core-persist's and
    # tested in Rust where it is written.
    It 'refuses an upgrade that is none, and writes nothing' {
        [string] $folder = Join-Path -Path $TestDrive -ChildPath 'upgrade'
        $none = {
            Get-XmipDatabaseScript -Server postgresql -From 1 -Path $folder -Confirm:$false -ErrorAction Stop
        } | Should-Throw
        $none.FullyQualifiedErrorId | Should-BeLikeString 'XmipDatabaseUpgradeRefused*'
        $none.Exception.Message | Should-BeLikeString '*is none*'
        Test-Path -LiteralPath $folder | Should-BeFalse
    }

    It 'takes only a server Xmip Storage keeps a database on, and a version from 1' {
        { Get-XmipDatabaseScript -Server rocksdb -From 1 -ErrorAction Stop } | Should-Throw
        { Get-XmipDatabaseScript -Server mssql -From 0 -ErrorAction Stop } | Should-Throw
    }
}

Describe 'Set-XmipSecret sets a secret through a node and lists them, never a value' {
    # ADR-0019, amendment 2026-10-29: a Location names its secret; the value
    # is kept in the Administration Database and set through a node's
    # operate listener. One cmdlet for the noun, listing a parameter on it.
    BeforeAll {
        $script:SecretPlace = Join-Path -Path $TestDrive -ChildPath 'secret'
        $script:SecretSnapshot = Join-Path -Path $script:SecretPlace -ChildPath 'snapshot.xmip'
        $null = New-Item -ItemType Directory -Path $script:SecretPlace
        Set-Content -LiteralPath $script:SecretSnapshot -Value "node = `"$($script:Cluster.Scope)`""
    }

    It 'takes a value as a secure string or a file, -List apart, and offers the kinds' {
        $command = Get-Command -Name Set-XmipSecret
        $command.ParameterSets.Name | Sort-Object | Should-BeCollection @('List', 'Path', 'Value')
        $command.Parameters['Value'].ParameterType | Should-Be ([System.Security.SecureString])
        $command.Parameters.Keys | Should-NotContainCollection 'Credential'
        Get-Command -Name Get-XmipSecret -ErrorAction Ignore | Should-BeNull
        $offered = [Xmip.PowerShell.SecretKinds]::new().CompleteArgument(
            'Set-XmipSecret', 'Kind', 'c', $null, @{})
        $offered.CompletionText | Should-BeCollection @('certificate')
    }

    It 'is refused in words by a surface that reaches no node, and -WhatIf sets nothing' {
        [string] $plain = [System.Guid]::NewGuid().ToString()
        [securestring] $drawn = ConvertTo-SecureString -String $plain -AsPlainText -Force
        [hashtable] $setting = @{
            Snapshot = $script:SecretSnapshot
            Name     = 'partner-x'
            Kind     = 'password'
            Value    = $drawn
        }
        Set-XmipSecret @setting -WhatIf | Should-BeNull
        { Set-XmipSecret @setting -Confirm:$false -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*reaches no node to set a secret*'
        { Set-XmipSecret -Snapshot $script:SecretSnapshot -List -ErrorAction Stop } |
            Should-Throw -ExceptionMessage '*lists no secrets*'
    }
}

Describe 'The debugger is set, activated and read by its own cmdlets' {
    BeforeAll {
        $script:DebugPlace = Join-Path -Path $TestDrive -ChildPath 'debugger'
        $script:DebugSnapshot = Join-Path -Path $script:DebugPlace -ChildPath 'snapshot.xmip'
        $null = New-Item -ItemType Directory -Path $script:DebugPlace
        Set-Content -LiteralPath $script:DebugSnapshot -Value "node = `"$($script:Cluster.Scope)`""
        [string] $script:Edi = "$($script:Cluster.Scope)/subscription/edi"
    }

    It 'asks before every act and opens a paused Journey by a parameter' {
        foreach ($name in @(
                'Set-XmipBreakpoint', 'Remove-XmipBreakpoint',
                'Enable-XmipDebugger', 'Disable-XmipDebugger')) {
            (Get-Command -Name $name).Parameters.Keys |
                Should-ContainCollection 'WhatIf' -Because "$name acts"
        }
        (Get-Command -Name Get-XmipScope).ParameterSets.Name | Sort-Object |
            Should-BeCollection @('Failed', 'Opened', 'Paused', 'Read')
    }

    It 'pipes a paused Journey into its type''s Resume, and no Dismiss' {
        $paused = [Xmip.Operate.XmipPausedJourneyRecord]::new(
            'j-1', 'b-1', 'm-1', $script:At[0], 'edi', 1, [DateTimeOffset]::UnixEpoch, $script:At[1])
        [hashtable] $acting = @{
            Snapshot      = $script:DebugSnapshot
            WhatIf        = $true
            WarningAction = 'SilentlyContinue'
            ErrorAction   = 'SilentlyContinue'
            ErrorVariable = 'refused'
        }

        $paused | Invoke-XmipAction -Action Resume @acting | Should-BeNull
        @($refused).Count | Should-Be 0
        $null = $paused | Invoke-XmipAction -Action Dismiss @acting
        $refused[0].FullyQualifiedErrorId | Should-BeLikeString 'XmipActionGrayed*'
    }

    It 'is refused in words by a surface that reaches no node, and -WhatIf sets nothing' {
        [hashtable] $over = @{ Snapshot = $script:DebugSnapshot; ErrorAction = 'Stop' }

        Set-XmipBreakpoint -Scope $script:Edi -WhatIf @over | Should-BeNull
        { Set-XmipBreakpoint -Scope $script:Edi @over } |
            Should-Throw -ExceptionMessage '*reaches no node to set a breakpoint*'
        foreach ($asking in @(
                { Get-XmipBreakpoint @over }
                { Remove-XmipBreakpoint -Id 'b-1' @over }
                { Enable-XmipDebugger @over }
                { Disable-XmipDebugger @over }
                { Get-XmipScope -PausedJourney @over }
                { Get-XmipScope -PausedJourney -Id 'j-1' @over })) {
            $asking | Should-Throw -ExceptionMessage '*reaches no node, so has no debugger*'
        }
    }
}

Describe 'Get-XmipReport lists every Report and opens one whose Quest probes a configuration' {
    # ADR-0072, amendment 2026-11-10: one noun for every Report, each saying
    # whether it is quick or a Quest probes first. Which Reports there are and
    # what a probe finds are xmip-core-report's and tested there; an entry is
    # found here by what it holds, never by its name.
    BeforeAll {
        $script:Reports = @(Get-XmipReport)
        $script:Quest = $script:Reports | Where-Object {
            $_.Kind -eq [Xmip.Abi.Operate.ReportKind]::Quest -and $_.Available -and
            $null -ne $_.Parameter
        } | Select-Object -First 1
        $script:CrossingsReport = $script:Reports | Where-Object {
            $_.Kind -eq [Xmip.Abi.Operate.ReportKind]::Quest -and $_.Available -and
            $null -eq $_.Parameter -and $_.Row -eq 'crossing'
        } | Select-Object -First 1
        $script:Quick = $script:Reports |
            Where-Object { $_.ReadBy -eq [Xmip.Abi.Operate.OperateAbi]::AuditReadEntrypoint }
        # A node is found by what it declares, the first in the names' order.
        [string] $script:Storing = @($script:Cluster.Nodes |
                Where-Object { $script:Cluster.Role[$_] -split '[,+]' -contains 'storage' })[0]
        $script:Probing = @{
            Name          = $script:Quest.Name
            Configuration = $script:Cluster.Path
            Node          = $script:Storing
            Parameter     = $script:Quest.Parameter.Choices[0]
        }
    }

    It 'lists every Report as an entry saying its kind in the runtime''s words' {
        $script:Reports.Count | Should-BeGreaterThan 1
        $script:Reports | ForEach-Object { $_ | Should-HaveType ([Xmip.Surface.ReportEntry]) }
        @($script:Reports.Kind | Sort-Object -Unique) |
            Should-BeCollection @([enum]::GetValues([Xmip.Abi.Operate.ReportKind]))
        $script:Reports | ForEach-Object { $_.Words.Name | Should-NotBeEmptyString }
        $script:Reports | ForEach-Object { $_.Words.Kind | Should-Be $_.Kind }
        # Every Report of Xmip's own is available since the Permission, Firewall & Proxy
        # Report (ADR-0072, amendment 2026-12-10); one not yet available is a
        # module's, and says what to expect.
        [object[]] $unavailable = @($script:Reports | Where-Object { -not $_.Available })
        $unavailable | ForEach-Object { $_.Expect | Should-NotBeEmptyString }
    }

    It 'names the cmdlet that presents a quick entry, and refuses a name that is none' {
        $shown = Get-XmipReport -Name $script:Quick.Name
        $shown.PresentedBy | Should-Be 'Get-XmipAudit'
        Get-Command -Name $shown.PresentedBy | Should-NotBeNull
        { Get-XmipReport -Name 'nowhere' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage "REFUSED:*$($script:Quick.Name)*"
    }

    It 'opens a Report its Quest probes for: tally and rows as objects, one row in full' {
        $opened = Get-XmipReport @script:Probing
        $opened | Should-HaveType ([Xmip.Surface.ReportProbed])
        $opened.Node | Should-Be $script:Storing
        $opened.Row | Should-Be $script:Quest.Row
        $opened.Done | Should-Be 'probed'
        $opened.Detail | Should-NotBeEmptyString
        $opened.Tally[0] | Should-HaveType ([Xmip.Surface.ReportCount])
        ($opened.Tally | Measure-Object -Property Count -Sum).Sum | Should-Be $opened.Rows.Count
        $opened.Rows[0] | Should-HaveType ([Xmip.Surface.ReportRow])
        Get-FormatData -TypeName 'Xmip.Surface.ReportRow' | Should-NotBeNull

        $full = Get-XmipReport @script:Probing -Row $opened.Rows[0].Name
        $full | Should-HaveType ([Xmip.Surface.ReportFull])
        $full.Name | Should-Be $opened.Rows[0].Name
        $full.Detail | Should-Be $opened.Rows[0].Detail

        # The probe is audited where the module's records go, and read back.
        (Get-XmipReport -Name $script:Quest.Name).TookMilliseconds | Should-NotBeNull
    }

    It 'opens a Quest that takes no parameter, its rows each named, one in full' {
        # The Permission, Firewall & Proxy Report's shape: no parameter, a row per crossing.
        $parameterless = $script:CrossingsReport
        [string] $receiving = @($script:Cluster.Nodes |
                Where-Object { $script:Cluster.Role[$_] -split '[,+]' -contains 'receiving' })[0]
        [hashtable] $crossings = @{
            Name          = $parameterless.Name
            Configuration = $script:Cluster.Path
            Node          = $receiving
        }

        $opened = Get-XmipReport @crossings
        $opened.Parameter | Should-BeNull
        $opened.Row | Should-Be $parameterless.Row
        $opened.Detail | Should-NotBeEmptyString
        $opened.Rows.Count | Should-BeGreaterThan 0
        @($opened.Rows.Name | Sort-Object -Unique).Count | Should-Be $opened.Rows.Count
        $full = Get-XmipReport @crossings -Row $opened.Rows[0].Name
        $full | Should-HaveType ([Xmip.Surface.ReportFull])
        $full.Says | Should-NotBeEmptyString
        { Get-XmipReport @crossings -Row 'the first' -ErrorAction Stop } |
            Should-Throw -ExceptionMessage 'REFUSED:*'

        # Given a publication by its path, it counts from it: the same
        # rows, every row in the tally; a file that cannot be read is
        # refused as one.
        [string] $published = Join-Path -Path $TestDrive -ChildPath 'published.xmip'
        Set-Content -LiteralPath $published -Value "node = `"$($script:Cluster.Scope)`""
        $counted = Get-XmipReport @crossings -Publication $published
        $counted.Detail | Should-Be $opened.Detail
        ($counted.Tally | Measure-Object -Property Count -Sum).Sum |
            Should-Be $counted.Rows.Count
        [string] $none = Join-Path -Path $TestDrive -ChildPath 'none.xmip'
        { Get-XmipReport @crossings -Publication $none -ErrorAction Stop } |
            Should-Throw -FullyQualifiedErrorId 'XmipPublicationUnread,Xmip.PowerShell.GetXmipReportCommand'
    }

    It 'shows the configured Send Location port in a full crossing without exposing the address' {
        $report = $script:CrossingsReport
        $file = Join-Path -Path $TestDrive -ChildPath 'Bound destination.xmip'
        Set-Content -LiteralPath $file -Value @"
[service]
name = "xmip"
cluster_name = "$($script:Cluster.Name)"
[nodes.$($script:Sender)]
roles = "sending, storage"
capabilities = ["invoice-delivery"]
[[xmip_applications]]
name = "Trade"
[[xmip_applications.send_ports]]
name = "Invoices"
requires = ["invoice-delivery"]
[[applications]]
name = "Trade"
[[applications.send_ports]]
name = "Invoices"
node = "$($script:Sender)"
address = "sftp://example.invalid:2222/out"
"@
        $ask = @{ Name = $report.Name; Configuration = $file; Node = $script:Sender }
        $rows = (Get-XmipReport @ask).Rows
        $rows.Count | Should-Be 1
        $full = Get-XmipReport @ask -Row $rows[0].Name
        $full.Says.Contains('configured destination port 2222') | Should-BeTrue
        $full.Says.Contains('example.invalid') | Should-BeFalse
    }

    It 'opens every Quest the runtime probes on the cluster''s file, each row by its own word' {
        # A Report reading the cluster's file whole is opened as one reading
        # a node's slice is (ADR-0072, amendment 2026-12-09).
        [object[]] $opens = @($script:Reports | Where-Object {
                $_.Opens -and $_.Kind -eq [Xmip.Abi.Operate.ReportKind]::Quest })
        $opens.Count | Should-BeGreaterThan 1
        foreach ($entry in $opens) {
            [hashtable] $opening = @{
                Name          = $entry.Name
                Configuration = $script:Cluster.Path
                Node          = $script:Storing
            }
            if ($entry.Parameter) {
                $opening.Parameter = $entry.Parameter.Choices[0]
            }
            $opened = Get-XmipReport @opening
            $opened.Row | Should-Be $entry.Row -Because $entry.Name
            $opened.Rows.Count | Should-BeGreaterThan 0 -Because $entry.Name
            (Get-XmipReport @opening -Row $opened.Rows[0].Name).Name |
                Should-Be $opened.Rows[0].Name -Because $entry.Name
        }
    }

    It 'opens a quick Report the runtime reads, and says it was read' {
        # One of what a running node publishes is refused in why, the test
        # cluster's node running nowhere here; the first that reads the
        # configuration alone says it was read.
        [object[]] $reading = @($script:Reports | Where-Object {
                $_.Opens -and $_.Kind -eq [Xmip.Abi.Operate.ReportKind]::ExistingData })
        $reading.Count | Should-BeGreaterThan 0
        [object] $read = $null
        [object] $opened = $null
        [int] $at = 0

        while ($null -eq $read -and $at -lt $reading.Count) {
            [object] $entry = $reading[$at]
            $at++

            # A refusal is the cmdlet's non-terminating error, an answer tested
            # rather than caught.
            [hashtable] $opening = @{
                Name          = $entry.Name
                Configuration = $script:Cluster.Path
                Node          = $script:Storing
                ErrorAction   = 'SilentlyContinue'
                ErrorVariable = 'refused'
            }
            $opened = Get-XmipReport @opening
            if ($refused.Count -eq 0) {
                $read = $entry
            }
            else {
                $refused[0].Exception.Message | Should-BeLikeString '*is not running here*'
            }
        }

        $read | Should-NotBeNull
        $opened.Done | Should-Be 'read'
        $opened.Row | Should-Be $read.Row
        $read.PresentedBy | Should-BeNull
    }

    It 'refuses to probe a quick entry for what it is, before the file is read' {
        # A cluster's file and no -Node: the Report is refused, not the file.
        [string] $reader = [Xmip.Abi.Operate.OperateAbi]::AuditReadEntrypoint
        { Get-XmipReport -Name $script:Quick.Name -Configuration $script:Cluster.Path -ErrorAction Stop } |
            Should-Throw -ExceptionMessage "REFUSED:*$reader*"
    }

    It 'refuses a blank -Row rather than writing nothing' {
        [string] $refusal = 'ParameterArgumentValidationError,Xmip.PowerShell.GetXmipReportCommand'
        foreach ($blank in @('', '   ')) {
            { Get-XmipReport @script:Probing -Row $blank -ErrorAction Stop } |
                Should-Throw -FullyQualifiedErrorId $refusal
        }
    }

    It 'offers the names and the choices of the Report named on Tab, from the runtime' {
        [Xmip.PowerShell.ReportWords] $words = [Xmip.PowerShell.ReportWords]::new()
        $words.CompleteArgument('Get-XmipReport', 'Name', '', $null, @{}).ListItemText |
            Should-BeCollection $script:Reports.Name
        [object[]] $offered = @($words.CompleteArgument(
                'Get-XmipReport', 'Parameter', '', $null, @{ Name = $script:Quest.Name }))
        $offered.ListItemText | Should-BeCollection $script:Quest.Parameter.Choices
        # A choice holding a space is offered quoted, so Tab gives a line
        # that reads.
        foreach ($choice in $offered) {
            [string] $quoted = $choice.ListItemText.Contains(' ') ?
            "'$($choice.ListItemText)'" : $choice.ListItemText
            $choice.CompletionText | Should-Be $quoted
        }
        (Get-Command -Name Get-XmipReport).Parameters['Name'].Attributes |
            Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } |
            Should-BeNull
    }

    It 'probes for every choice its entry names, by that name, and says a record behind it' {
        # Every regulation the runtime lists is named where the module says
        # what the cmdlet takes, so the help says what Tab offers.
        [string] $help = [System.IO.File]::ReadAllText(
            (Join-Path -Path $PSScriptRoot -ChildPath '../README.md')) -replace '\s+', ' '
        [object[]] $records = @(foreach ($choice in $script:Quest.Parameter.Choices) {
                $help.Contains("``$choice``") | Should-BeTrue -Because "the help names $choice"
                [hashtable] $probing = $script:Probing.Clone()
                $probing.Parameter = $choice
                $opened = Get-XmipReport @probing
                $opened.Parameter | Should-Be $choice
                foreach ($row in $opened.Rows) {
                    (Get-XmipReport @probing -Row $row.Name).Behind |
                        Where-Object -Property Kind -EQ 'record'
                }
            })
        $records.Count | Should-BeGreaterThan 0
        $records | ForEach-Object { [string] $_ | Should-BeLikeString 'record: *' }
    }
}
