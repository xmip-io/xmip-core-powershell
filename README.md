# xmip-core-powershell

The PowerShell operator surface: cmdlets and objects over the Xmip ABI, plus
a live Xmip status segment in the interactive prompt. A surface module
(ADR-0011, ADR-0012 clause 11) among the operator surfaces ADR-0014 names.

**Not a subprocess.** An earlier design had this module driving the `xmip`
executable and shaping its JSON into objects; ADR-0014 replaced it, and its
amendment of 2026-08-26 says why one definition of what an operator can do,
held at the ABI, is what keeps two surfaces from drifting apart. Here every
surface calls the same ABI, so drift of that kind has nothing to grow from.

PowerShell Core runs on .NET, so this module shares its binding assembly with
the `cli` and `gui` surfaces: the binding is `Xmip.Abi` in xmip-core-abi
(`dotnet/Xmip.Abi`), and what calls through it `Xmip.Operate`, beneath
`Xmip.Surface`, in xmip-core-operate, each referenced as a project, and
nothing in this repository declares a struct of the header's own. What it
adds is the PowerShell shape:
cmdlets with approved verbs, objects on the pipeline rather than text, and
`-WhatIf` on anything that changes the estate.

## State

Scaffolded, which is what `architecture.toml` says: `maturity = "scaffolded"`.
Three cmdlets describe the binding — `Get-XmipAbi`, `ConvertFrom-XmipStatus` and
`Get-XmipModuleDescriptor` — and emit what `xmip abi`, `status` and
`probe` render: `AbiBoundaries` (both boundaries), `StatusMeaning`, and the
probe's own `ModuleProbed` — a library it cannot load refused with its
`Unloadable`, else `Conforms` and `Refusal`, the runtime loader's answer
through `xmip_module_probe_v1` (ADR-0012, amendment 2026-11-17), the lines
the module logged on the verbose stream. Five read a
running Xmip: `Get-XmipHealth -Scope`, each record with `From` and `To`,
`Cluster`, the cluster as every surface shows it, its short name, and
`ClusterTitle`, what its tooltip carries (ADR-0028, amendment 2026-11-28),
and `Source`, where it was read — at a node that gathers its cluster's view,
a node declaring the monitoring role, which `-Local` and `-Remote` then
answer for the whole cluster, who gathered it and how many of its nodes it
reached, in the runtime's words (the design approved 2026-11-12, section
3.5);
`Get-XmipScope [-Scope]`, the drill —
the `ScopeItem` `xmip show` and `list` render, the cluster when no scope
is named, `-Scope xmip:///CL1/*` the level beneath it worst first, and each
row's `Worst` the next scope on the way to the cause, its `CameFrom` and
`WentTo` where its work came from and went, in the runtime's words
(ADR-0052, amendment 2026-11-11), and a node's own row its `Purpose`, what the
node is for, each role it declares with its meaning, a line each, empty on
every other row (`node::NodeRole::purpose`; ADR-0056, amendment 2026-11-13;
the owner, 2026-11-12: *what are nodes purpose*); the two acts the
boundary carries,
`Suspend-XmipScope -Scope [-Who]` (the user the session runs as when omitted,
`ScopeOperation.Who`, the rule `xmip pause --who` and the GUI follow;
over `-Remote` the node takes every act as the subject of the client
certificate presented, over `-Local` as the user the session runs as, only
where the role its `[operate]` grants may act — ADR-0009; ADR-0014,
amendments 2026-10-12 and 2026-10-13) and
`Resume-XmipScope -Scope`, both with
`-WhatIf` and both emitting the `ScopeOperation` `xmip pause` renders, and
`Test-XmipNodeConfiguration -Path`, which emits the `ConfigurationVerdict`
`xmip validate` renders. There is no Start-, Stop- or Restart-XmipScope:
the boundary has no such call, because the thing that watches must not be able
to stop the thing it watches. One reads what every Xmip program recorded:
`Get-XmipAudit` (below). Three list what a node publishes for an operator to
act on, and with a parameter act on one — one cmdlet for each noun, the act
a parameter set, as `xmip subscriptions`, `xmip
event-subscriptions` and `xmip dead-messages` take it as an option
(ADR-0014, amendment 2026-09-15; ADR-0052).

`New-XmipCertificate` makes and signs a person's certificate for reaching a
node's operate listener, the phone first (ADR-0034, amendment 2026-10-15):
client authentication alone, its subject the person, `CN=<person>`, which is
the caller the listener proves and grants the role its `[operate]` lists
`CN=<person>` with, none where none does.
`New-XmipCertificate -Operator <person> -Path <folder>` makes a fresh key and
a request naming the person — as their directory knows them,
`alice@example.org` — as `operator.key` and `operator.csr`, and emits an
`OperatorRequested`; `New-XmipCertificate -Request <request> -Configuration
<node configuration> -Path <chain>` signs it by the authority that node
configuration's `[provision.operator]` names, for its `lifetime`, and emits
an `OperatorSigned`, the configuration being the node's signed slice, read
as its trust admits it, so one edited by hand is refused (ADR-0031,
amendment 2026-11-19); a request asking more than client authentication for a
person is refused in the runtime's words, and nothing is overwritten. Both
take `-WhatIf` and `-Library`, and the first pipes into the second by its
`Request`. Running the signing is the approval, out of band. The key and the
request are written by the runtime as private files, readable by the user it
runs as alone, the key never in the session's memory, and the chain whole and
synced by the runtime too; they and the rules are
the runtime's (`xmip_operate.h` section 19), reached through
`OperatorCertificate` in `Xmip.Surface`, the ones `xmip certificate`
uses. `New-XmipCertificate -Node <node> -Cluster <cluster> -Authority
<folder> -Name <name>, <name> -Path <folder>` issues a node put on a machine
of its own a fresh key and a certificate for server and client
authentication from the cluster's authority kept in that folder, made there
where none is, for its own name and every `-Name`, written as `node.pem`,
`node.key` and `anchors.pem` — the files its `[operate]` names — and emits a
`NodeCertified` (ADR-0015, amendment 2026-10-21; `xmip_operate.h` section
22, through `NodeCertificate`).

The cluster's authority, the premises' own ACME service, and a node's
certificate across an air gap (ADR-0034, amendment 2026-10-22):
`New-XmipCertificate -Authority <folder> -Cluster <cluster> [-Publish
http://host:port]` sets the authority up and records the plain-HTTP address
its revocation list and certificate are fetched from;
`Get-XmipCertificate -Authority <folder>` reads it and every certificate it
signed with its standing (`AuthorityState`, `AuthorityRecord`), with the act
a parameter on it — `-Serial <serial> -Revoke [-Reason <word>]`,
`-Export <file> [-Format Pem|Der|Crl]`, `-Backup <folder>` — and
`Get-XmipCertificate -Path <file>` says whether a certificate's renewal is
due (`CertificateStanding`). On a node no network reaches the authority
from, `New-XmipCertificate -Node <node> [-Name <names>] -Path <folder>`, no
`-Authority`, writes `node.next.key` and the request `node.csr`
(`CarriedRequest`); `New-XmipCertificate -Request node.csr -Authority
<folder> [-Name <names>] [-Path <file>]` signs it where the authority is
kept (`CarriedSigned`), a `CarriedRequest` piping in by its Request; and
`New-XmipCertificate -Import <chain> -Path <folder>` checks it and makes it
the node's (`CarriedImport`). Every act asks with -WhatIf and -Confirm and
is audited; the rules are the runtime's (`xmip_operate.h` section 23),
through `AuthorityCertificate`, the one `xmip certificate` uses.

`Get-XmipDatabaseScript -Server <postgresql|mssql|mariadb> -From <version>`
emits a `DatabaseScript` — its `Name`, `04-<domain>-upgrade-<from>-<to>.sql`,
and its `Text` — for each Xmip database on that server, the difference
between the schema version the databases hold and this build's, or `-To`
(open problem 41; ADR-0015, amendment 2026-10-20). An upgrade only adds:
tables, columns and indexes, and the version it reached; IT runs each as
the schema's owner, as `deploy/database/<server>/README.md` says. `-Path`
writes them into a folder, made where missing, under `-WhatIf` and
`-Confirm`, and nothing is overwritten. One that is none — before the first
release, every one — is refused in the runtime's words. The scripts are the
runtime's (`xmip_operate.h` section 20), reached through `RuntimeDatabases`
and written by `DatabaseScripts` in `Xmip.Surface`, the ones `xmip
database` uses. The schema version each database holds is a node's health
record, `Get-XmipHealth xmip:///<cluster>/node/<node>/storage/*`, and which
Storage the node uses and whether it answers is the one above them,
`Get-XmipHealth xmip:///<cluster>/node/<node>/storage`: Fine, or Done where
no Storage node answered, each named with what it last came to, and each
standby with whether its primary says it follows it now — *a standby
following the primary*, or *not following the primary* as soon as the
primary knows it went (ADR-0056, amendment 2026-11-22); on a Storage
node, whether it is the primary or a standby (ADR-0056, amendment
2026-10-22). A node's membership of its cluster is the record beside them,
`Get-XmipHealth xmip:///<cluster>/node/*/membership`: Working until the
node's row is in Xmip Storage, Fine saying since when it is a member, where
it answers and the save it runs, and Stressed where that save is not its
peers' (ADR-0056 and ADR-0031, amendments 2026-11-13), and Done where a
later start of the node is its member — its own start refused as
superseded, or registered before a successor that runs beside it (ADR-0056,
amendment 2026-11-20) — in the runtime's words. Which endpoints take large
Messages is each Location's record, `Get-XmipHealth
xmip:///<cluster>/node/<node>/receive/*`, its `Evidence` saying `started at
<address>; takes large Messages` where its Location and Port say
`allow_large_message` (ADR-0018, amendment 2026-12-03); the module shows it
as the node said it. No cmdlet designs a Location or a Port: that is
`cluster.xmip`'s, edited in the VS Code designer or the Operation Desktop's
Configure page.

`Get-XmipSubscription` lists the Subscriptions the cluster's nodes route by
(ADR-0013, amendment 2026-09-30): a Subscription picks a published Message up
and opens a Journey, drawn in an Xmip Application and bound in a node's TOML.
`Get-XmipSubscription -Pattern <pattern> -Location <scope> -Name
<subscription> -Sort <column> -Descending` emits each `SubscriptionRecord` —
its name, the node, the Application, its filter, where it leads, its state,
who paused it, what it picked up and what it holds — and
`Get-XmipSubscription -Location <node scope> -Name <subscription>
-Pause|-Resume -Who <name>`, with `-WhatIf` and `-Confirm`, emits the
`SubscriptionOperation`; a listed Subscription pipes into an act by its Node
and Name. Paused, the Messages it matches are held — kept in the node's
runtime store, counted, not picked up — and a pause survives a restart of the
node; resumed, it picks up what it held, oldest first. There is no `-Remove`:
a Subscription is added and removed in the TOML configuration of the Xmip
Application that draws it. The node audits an act as `subscription.pause` or
`subscription.resume`.

`Get-XmipEventSubscription` lists the Event subscriptions the cluster's nodes
hold (ADR-0065, amendment 2026-09-29) — not Subscriptions: an Event
subscription hands Events to a Party and picks no Message up. Its node is
the one its subscriber connected to, not the one it hears: it hears the
matching Events of every node of the cluster (amendment 2026-10-02), and the
links that carry them between nodes are the cluster's and never listed; a
member a node there does not hear is written as a warning beside the
records, one line each — `RX1: not hearing <node> since <time>: <why>` —
so no Event is missing silently.
`Get-XmipEventSubscription -Pattern <pattern> -Location <scope> -Id <n>
-Sort <column> -Descending` emits each `EventSubscriptionRecord` — its
number, the subscriber, the cluster, the node, the action, the state and its
queue's counts — and `Get-XmipEventSubscription -Location <node scope> -Id
<n> -Pause|-Resume|-Remove -Who <name>`, with `-WhatIf` and `-Confirm`, emits
the `EventSubscriptionOperation`; a listed Event subscription pipes into an
act by its Node and Id. The node audits an act as `event.pause`,
`event.resume` or `event.remove`.

`Get-XmipDeadMessage` lists what each node's Dead Message Queue keeps
(ADR-0052, amendment 2026-10-01): every accepted Message that no
Subscription matched, kept in the Ledger with its receive context. It is not
a dead letter queue: a failed Message never goes there.
`Get-XmipDeadMessage -Pattern <pattern> -Location <scope> -Message <id>
-Sort <column> -Descending` emits each `DeadMessageRecord` — its node, the
Message's identifier, its place in the queue, the Receive Location it arrived
at, when, and its gate verdicts, promoted properties and every
Subscription's decline as name and value pairs — the oldest first; a table
lists them and `Format-List` opens one with every pair. `Get-XmipDeadMessage
-Location <node scope> -Message <id> -Replay -Who <name>`, with `-WhatIf`
and `-Confirm`, emits the `DeadMessageOperation`; a listed entry pipes into a
Replay by its Node and Message. Replay, once a Subscription is added or
fixed, routes the Message again against the node's Subscriptions of now,
opens a Journey for each match and takes it out of the queue, once; a
Message that still matches nothing stays, and the Replay is refused in
words. The node audits it as `dead-message.replay`.

`Get-XmipInstance` lists the Instances of each Work Process (runtime-model.md
section 22; ADR-0066, amendment 2026-11-25), as `xmip instances` does: a
node publishes the newest twenty of each Work Process it runs.
`Get-XmipInstance [-WorkProcess] <name> -Location <scope> -Instance <id>`
emits each `WorkProcessInstanceRecord` — its node, Work Process and
identifier, its state (running, waiting, failed, dismissed or completed),
what it waits for and until when, each Correlation it holds a key in, why it
failed and the Journey whose turn failed it, its own values, its turns and
its history of Messages — a table lists them and `Format-List` opens one;
an Instance asked for and not listed is refused in words.
`Get-XmipInstance -FailedMessage` emits each `FailedMessageRecord` that
failed in a Work Process's queue, how many wait in each said with
`-Verbose`. An Instance takes no act of its own: the Message that failed it
is retried or dismissed by `Get-XmipScope -Scope <node scope> -Journey <id>
-Retry|-Dismiss` (below), at the node that runs the Work Process, or piped:
`Get-XmipInstance -FailedMessage | Get-XmipScope -Retry`; Retry takes its
turn again from where the Instance stood, Dismiss ends the Instance. Which
Instances a call selects is the runtime's (`operate::surface::instance_query`,
asked through `WorkProcessInstanceQuery` in `Xmip.Surface`), the one `xmip
instances` and the GUI's Instances view ask too.

Every act above, and `-Retry` and `-Dismiss` below, is asked at the door of
the node the module reaches: written to Xmip Storage with who asked, and
taken by the node that owns what it acts on (ADR-0014, amendment
2026-11-13). A taken act emits its record with `Outcome` `Taken`; one that
node has not taken yet emits it `Asked`, with a warning carrying the node's
sentence — it takes it as soon as it runs, and the act never expires; a
refused one is an error carrying the sentence. A snapshot is never acted
on: every act over `-Snapshot` is declined in one sentence.

`Set-XmipSecret -Name <name> -Kind password|key|certificate -Value <secure
string>` sets the secret a Location presents to the party it connects to, the
one its `secret = "<name>"` names (ADR-0019, amendment 2026-10-29); `-Path
<file>` in place of `-Value` reads a key's or a certificate's PEM, and
`-Location <node scope>` names the node it is set through, the one the surface
reaches where omitted, with `-WhatIf` and `-Confirm`, emitting the
`SecretOperation`. The node keeps it in the Xmip Administration Database,
sealed at rest, and a Location naming it presents it as it next connects; the
act is admitted by role and audited with the name, never the value.
`Set-XmipSecret -List` emits each `SecretRecord` — name, kind, when and by
whom it was set — and never a value: no surface reads one back out.

`Get-XmipReport` is the one noun for every Report (ADR-0072, amendment
2026-11-10). A Report presents existing data; a Quest probes for data to
present in a Report. `Get-XmipReport [-Name <name>]` emits a `ReportEntry`
for every Report, Xmip's own and every one a module adds, or the one named:
its `Kind` and its kind's `Words` — the name *Report*, it presents data that
already exists, or *Probing report*, it presents what a Quest probes first,
with the word and the meaning, the runtime's — whether it
is `Available`, what to `Expect` — *last probe took 4 ms*, read back from
where this module's records go, *not probed yet*, or *not yet available* —
and, for a quick one, `PresentedBy`, the cmdlet that presents it:
`Get-XmipAudit`, `Get-XmipDeadMessage`, `Get-XmipSubscription` or
`Get-XmipScope`, mapped here from the reader's entrypoint the runtime names.
`Get-XmipReport -Name <name> -Configuration <path> [-Node <node>]
[-Parameter <choice>] [-Row <name>]` opens a Report that presents what a
Quest probes: its Quest probes a node's configuration, or a cluster's
`cluster.xmip` sliced for `-Node`, told apart by what the file holds, and
changes nothing; it emits the `ReportProbed` — its `Tally`, a `ReportCount`
per state in the runtime's words, its `Row`, what a row is called, and
`Rows`, a `ReportRow` per requirement — or with `-Row` that
`ReportRequirement` in full, what is behind it and the actions that close
it; what a Quest does not answer is left empty. The parameter and the row
are the runtime's words, named by the entry, never a `-Regulation`, and a
blank `-Row` is refused as the line is bound; Tab offers the names and the
named Report's choices from the runtime's answer, never a ValidateSet. A
quick or not yet available Report given `-Configuration` is refused for what
it is before the file is read, and a name, a choice or a row that is none
is refused in the runtime's words, the one named by `-Name` found by the
runtime itself. Where the audit cannot be read, every Report is listed all
the same and the runtime's sentence is written as a warning. Each probe is
audited by the runtime as `quest.probe` under program `Xmip.PowerShell`.
The list and every answer are the runtime's (`xmip_operate.h` section 25,
through `ReportCatalog` in `Xmip.Surface`, the one `xmip report` uses); a
node's build only, so a remote build of the runtime refuses it in words.

The Messages that failed (runtime-model.md section 13; ADR-0013) are listed
and acted on through `Get-XmipScope`, where they are seen, rather than
cmdlets of their own: a Send Port's row, at `<node>/send/<Port>`, says in
its evidence how many failed wait in its queue and the last that failed and
why. `Get-XmipScope -Scope <cluster, node or Send Port scope> -FailedMessage
-Offset <place> -Limit <count>` emits each as a `FailedMessageRecord` —
its Journey's identifier, Send Port, place and why — read from Xmip Storage where the
node runs in the process, or the oldest its publication carries
(`[tuning] failed_window` of each Port, a hundred by default); `-Verbose`
says each Port's count and where its next page starts. `-Offset` is a place
in the Port's index of failed Messages where they are read from Xmip
Storage, as the last page's next said; a publication carries only its
node's window, each Message with its place in the Port's queue and none in
the index, so read from one `-Offset` is a place in the Port's queue and no
next follows. Objects
are emitted only for an answer, and an answer that lists none emits nothing
and no error. A surface that cannot list them — no node reached, no runtime
loaded, no publication read yet — writes a non-terminating error,
`XmipFailedMessagesNotListed`, saying `NOT LISTED:` and that whether any wait
is not known, not that none do; one that asked and Xmip Storage did not
answer writes `XmipFailedMessagesUnanswered`, saying `FAILED:` in the
runtime's words (`FailedMessageError`) — the sentences `xmip message` says
(`MessageOperation.Unlisted`).
`Get-XmipScope -Scope <Send Port or node scope> -Journey <id>
-Retry|-Dismiss -Who <name>`, with `-WhatIf` and
`-Confirm`, emits the `MessageOperation`; a row piped from `Get-XmipScope`
gives the scope, and a failed Message piped from `Get-XmipScope
-FailedMessage` or `Get-XmipInstance -FailedMessage` its node and Journey.
Retry sends it again, its tries begun anew; Dismiss writes
it Dismissed and takes it out of its Port's queue. A Message that failed at a
Work Process (`Get-XmipInstance -FailedMessage`) is acted on at the node
that runs it: Retry takes its turn again from where its Instance stood,
Dismiss ends the Instance. One scope, no wildcard,
or the act is refused in words. The node audits it as `message.retry` or
`message.dismiss`.

Each act is also recorded in this module's own audit, as every act of a
cmdlet is. `tests/Xmip.PowerShell.Test.ps1` holds the Pester
tests over them.

**`-Follow` keeps answering**, as `xmip --follow` does: `Get-XmipHealth
-Scope <scope> -Follow` and `Get-XmipScope [-Scope <scope>] -Follow` write the
answer now, then again each time the publication advances and the answer
changed, until Ctrl+C. The loop, the rematching of a wildcard at every change
and the "changed" test are `SurfaceFollow` in `Xmip.Surface`, the one the
executable's `--follow` runs too.

**Every object has a table view** (ADR-0014): `Xmip.PowerShell.Format.ps1xml`
ships beside the module and is named in the manifest, one view per type a
cmdlet emits — `HealthRecord`, `ScopeItem`, `ScopeOperation`,
`ConfigurationVerdict`, `ModuleProbed`, `StatusMeaning`,
`AbiBoundaries`, `AuditEntry`, `SubscriptionRecord`, `EventSubscriptionRecord`,
`DeadMessageRecord` (and a list view that opens one) and each noun's
operation, `MessageOperation` among them, and `ReportEntry` and `ReportRow`
as tables, `ReportProbed` and `ReportRequirement` as lists. A mood, an age and the figures in a column are the words
`English` in `Xmip.Surface` says, the words `xmip` and the web views say;
an outcome is OK or REFUSED; `Format-List` still shows everything. A
`ScopeItem`'s row wraps, so a node's `Purpose` stands beneath its scope, as
`xmip list` writes it beneath the row, and every cell, the figures too, is
shown whole rather than cut (2026-11-13). Beneath a row's six figures
stands its `Pressure`, the pressure on what a node bounds, on one line as
`xmip list` says it (`English.Pressure`; ADR-0076 clause 5); its
`Published` lists each figure as a `PressureFigure`, a table of its
`Word`, its `Figure` and its `Meaning`, the runtime's words a screen gives
as the figure's tooltip, so `(Get-XmipScope -Scope <pressure
scope>).Pressure.Published` says what each figure of a Stressed resource
means. A row's `MoodMeaning` says what its mood means, the runtime's
sentence (`observe::Health::meaning`) a screen gives as the mood's tooltip
beside the evidence; `Format-List` shows it.

**The cmdlets read the surface `xmip` reads** (ADR-0052 clause 1). The
four that take a `-Scope` take `-Remote`, `-Local` and `-Snapshot` as
`xmip` takes `--remote`, `--local` and `--snapshot`, in the same order — a
node's operate address on another machine, then a node's local endpoint on
this one, then one cluster's snapshot, then `powershell.toml` — because
both decide by the runtime's one precedence (`operate::surface::choice`,
which `SurfaceChoice.Stated` in `Xmip.Surface` asks through section 28.2).
`-Library` names the runtime library a cmdlet calls the runtime through and
chooses no surface; `xmip` links the runtime and takes none (ADR-0014,
amendment 2026-11-17). A `-Scope` may be a wildcard over the scopes that
exist, `Get-XmipHealth -Scope 'xmip:///CL1/node/RX*'`, selected by the
runtime's one rule, the one `xmip` selects by: each topmost scope it names
is answered in turn and none is rolled up with another, and a pattern that
names nothing is a non-terminating error that says REFUSED, the pattern and
what there is. `Test-XmipNodeConfiguration -Library` finds its runtime as
every cmdlet does. Until 2026-09-24 every one of them demanded `-Library`,
loaded the binding itself and took a scope literally.

The public contract is the cmdlet names and the shape of the objects they
emit. Both are pre-alpha and unstable, like the cli's output — but objects, so
a caller filters and compares rather than parsing.

## The prompt

When the module is imported into an interactive shell it adds a compact,
colored segment such as `[R:12 P:11 S:10]` to the prompt already
installed, where posh-git puts a repository's state — after the path and
before the closing `>`, as in `D:\Repos\Xmip [main] [R:12 P:11 S:10]>`
(the owner, 2026-09-18) — and says it the same way and no wider: five
figures with their letters — R, P and S for what the three stages count
(Streams received, Journeys in process, Messages sent — each counted on its
own stage, `IOperatorSurface.MessagePath`), T for Retrying and F
for Failed. No mood is spelled out; the color carries it: a stage letter is
green, yellow or red by the worst leaf on that stage, T is yellow and F is
red (the owner, 2026-09-15; ADR-0052). T and F are there only when something
is retrying or has failed, so a quiet cluster reads `[R:12 P:11 S:10]` and
a troubled one `[R:12 P:11 S:10 T:3 F:1]`, T in yellow and F in red. A colon
stands between a letter and its number wherever there is a number (the
owner, 2026-09-18). It wears posh-git's clothes, by the owner's word the same
evening: yellow brackets, the cyan posh-git gives a branch in step with its
remote for a stage that is fine, and posh-git's own `≡` when every stage is
fine and nothing is retrying or failed. It keeps posh-git's order too,
`[main ≡ +0 ~1 -0]` there and `[CL1 ≡ R:12 P:11 S:10]` here: first what the
prompt is at — the node's name where it follows one node, the cluster's
where it follows a cluster, a node that gathers its cluster's view among
them, read from what every published scope shares and never from a name, in
the color of the worst stage — then `≡` when
square, then the counts. R, P and S are the stage letters; a cluster or a
node is called whatever its operator called it, and that name says nothing
about what it does. A count is kept short in K, M and G, `R:5.3K`,
`S:1.2M`, because Xmip counts past what an integer holds and a line that
grows with its numbers goes wild. A count written that short hides its own
movement, so its number is painted by which way it is going since the last
publication: orange where it rose, magenta where it rose by a tenth or more,
cooler where it fell, icy where it fell by as much. The letter keeps the
mood's color; a count below a thousand shows its own movement and is not
painted. A stage figure the publisher has not published is a
dash, never a zero. It composes with posh-git and other prompt
providers rather than replacing their result, and restores the prompt it
found when the module is removed. A background observer follows the shared `Xmip.Surface` change
stream and updates an in-memory segment; the prompt itself performs no runtime
call, file read, subprocess, wait, or poll. Which surface it follows is stated
in `powershell.toml` beside the module, with the same `[Xmip]` keys as
the GUI hosts and the executable — `Surface = "local" | "snapshot" |
"remote"`, `Local`, `Snapshot`, `Address` — and never
guessed (ADR-0052 clause 3). Local, it follows the node on this machine
whose `[operate] local` names the endpoint `Local` names, over gRPC on a
named pipe on Windows and a Unix domain socket elsewhere, the node taking
every act as the user this session runs as (ADR-0014, amendment
2026-10-13), and `-Local` does the same. On Linux and macOS the socket is
in its node's folder in `/run/xmip` or `/var/run/xmip`, or in the folder
`XMIP_RUNTIME_DIRECTORY` names for a node no service manager started,
which this session must name as the node's did (ADR-0014, amendment
2026-11-15). Remote, it follows a node over gRPC to its operate
listener at `Address`, `host:port`, and is told when the node's publication
advances (ADR-0014, amendment 2026-10-12): the runtime's remote surface
(`xmip_operate.h` section 17), inside Xmip's mutual TLS always — it presents
the certificate `Certificate` and `PrivateKey` name and takes the node only
where its certificate reaches `TrustAnchor` (else `XMIP_CERTIFICATE`,
`XMIP_PRIVATE_KEY`, `XMIP_TRUST_ANCHOR`), and `-Remote` does the same
(ADR-0063). With no
surface named, no node is named, and the prompt shows nothing, as posh-git shows nothing outside a
repository: that Xmip is connected is obvious where the figures show (the
owner, 2026-09-18). Only a document that names a surface this build does not
know says a word, `[Xmip misconfigured]`. The mood's color is
the one the runtime names for it (`observe::Health::color`, ADR-0041, asked
through `Xmip.Surface`); the console paints the nearest of its sixteen, and the
name takes the color of the worst stage by the runtime's own worst-first
order.

Over several System Tests rolls the prompt follows one cluster and says how
many it is not showing, `[<cluster>+1 ≡ R:1.2K P:240 S:238]` (ADR-0052,
amendment 2026-09-20). Each stage figure is what that stage moves per
second between two publications (`FigureFlow`), not a total since the roll
began, written without its `/s`: `R:0` says stalled, which a rising total
never can, and a dash says there has been only one publication so far. T
and F are on the line only when above zero. `xmip --snapshot <path>` names
which cluster the command line reads; it answers one cluster per invocation
and shows totals, because a single reading has no interval to take a rate
over.

## What it audits

The module audits as program `Xmip.PowerShell` through the audit capability,
reached through the runtime's library (ADR-0062; `ModuleAudit` over
`ProgramAudit` in `Xmip.Surface`). Every cmdlet derives from `XmipCommand`,
which records, once for all of them: every error a cmdlet writes or ends
on, and every exception that leaves it, as a `Failure` whose action is the
cmdlet's name, with its bound parameters, the user, the error's identifier,
category and target as properties — each value said by
`ProgramAudit.Properties`, the one flattening the estate's script module
uses too, a table as its `name=value` pairs and a list joined; and, for the two acts that change the
estate, `Suspend-XmipScope` and `Resume-XmipScope`, each scope's `Begin` and
`Finished`. The prompt records what it used to swallow as action `prompt`: a
publication it could not read (once until a tick reads again), a document
that names a surface this build does not know, and whatever else ended its
observer. Anything the module leaves unhandled in the session is recorded as
`unhandled` from the import on. Records go to `<AuditDirectory>/audit.toml`,
`AuditDirectory` in `powershell.toml`'s `[Xmip]` table resolved from
beside the module; unset, the capability decides — `XMIP_AUDIT_DIRECTORY`,
else the operating system's log, which also takes a record the directory
cannot.

## Reading the audit

`Get-XmipAudit` reads that file back — every program's records in it, not
only this module's — through the audit capability's one reader
(`ProgramAudit.Read` in `Xmip.Surface`, over `xmip_audit_read_v1`; ADR-0062,
amendment 2026-09-29), the reader `xmip audit` and the web's Audit view
call. It emits each `AuditEntry` whole, newest first:

```powershell
Get-XmipAudit -Pattern <pattern> -Location <scope> -ComputerName <name>
    -Program <name> -AuditId <id> -Severity <word> -Action <word>
    -From <datetime> -To <datetime> -Sort <column> -Ascending
    -First <n> -Skip <n> -IncludeTotalCount -Verify
```

`-Verify` emits, instead of the records, one `AuditChain` for each writer of
the records matched — a node's location, or a program's name — its chain
walked whole: `Writer`, `Records`, `Whole`, and `Said`, OK or FAILED with
the first place it breaks, a record deleted, changed or out of order
(ADR-0070 clause 5). After them comes one `AuditFragment` for each part of
the file that is not a whole record — `Offset`, `Length`, `Sealed` and
`Said`: a record whose write was interrupted, which the next append kept as
written and sealed, in no chain, said FAILED; or the file's end, a write
still going on or not yet sealed, said UNFINISHED. It reads no payload, so an Observer may run it
(ADR-0009, amendment 2026-09-06).

Each parameter is a word of the query and means what the capability says:
`-Pattern` is `*` and `?` over the location each record's process declared
(a record with none is at the root, which only `*` names), `-Location` a scope
and everything beneath it, `-ComputerName` the query's `host` — the records
of programs that declared no location on that machine — and `-AuditId` one
record, which also binds from the pipeline. `-From` and `-To` are
`[datetime]`: Get-Date's local time is converted to UTC, and a time with no
kind, `[datetime]'2026-09-29'`, is UTC, as the capability reads a time with
no zone and as `xmip audit --from 2026-09-29` means it. Paging is
PowerShell's own: `-First` is the page (the capability's 100 when omitted,
1000 at most), `-Skip` where it starts, `-IncludeTotalCount` how many matched.
Tab offers `-Severity`, `-Sort` and `-Action` the words the capability
answers with, so the module keeps no list of them. A query the capability
does not take ends with its REFUSED sentence (`XmipAuditQueryRefused`); with
no audit directory stated there is nothing to read, and it ends saying so
(`XmipAuditDirectoryUnstated`).

## Seeing it

In a fresh pwsh, nothing imported yet, from the estate root. The module
talks to Xmip through the runtime library, xmip-core-operate's, so that is
built first:

```powershell
cargo build --manifest-path module/core/operation/operate/Cargo.toml
dotnet build module/core/operation/powershell/src/Xmip.PowerShell
Import-Module posh-git
Import-Module ./Xmip/Xmip.psd1
Import-Module ./module/core/operation/powershell/src/Xmip.PowerShell/bin/Debug/net11.0/Xmip.PowerShell.psd1
Start-XmipTest -Suite System -Test RoundTrip `
    -Nodes RX1, PX1, TX1 `
    -NodeRole @{ RX1 = 'receiving'; PX1 = 'processing'; TX1 = 'sending' }
```

The three node names are arguments, nothing more: name them anything a
file can be called. `RX1`, `PX1` and `TX1` are how the owner names nodes
(ADR-0056, amendment 2026-11-12), a reminder to the person; what each does
is the `-NodeRole` beside it, and Xmip never reads the name. The cluster's
name is the Reference Environment's, the short name it declares, and the
shipped `powershell.toml` follows that roll's snapshot. A node of your own,
such as the one `doc/getting-started.md` starts, is named by its local
endpoint: `Get-XmipHealth -Scope xmip:///<cluster> -Local xmip-<node>`
answers every leaf, the node, each module it loaded, each Location, the
Subscriptions and the Send Ports, with what each has done.

Press Enter after the import and the prompt is as it was, with no segment,
until the roll publishes; a few seconds after the roll starts it says
`[R:12 P:11 S:10]`, in color, and moves on every Enter. `Stop-XmipTest`
ends the roll. Build before you import, never after, in the same session: a
loaded module locks its assemblies, and a build into them fails. For that
reason the import belongs in the session that wants the segment and not in
a console's start-up command line or a profile: a console that always holds
the module always blocks its build, and it is `pwsh`, so
`Get-Process -Name xmip-*` does not find it. posh-git must be loaded for the
segment to sit beside a repository's state; a console started with
`-NoProfile` has skipped the profile that imports it.

`Start-XmipTest` tells the prompt in its session which snapshot its roll
publishes, so the prompt follows the roll it started, whatever the shipped
document names (ADR-0052, amendment 2026-09-18). A roll started in another
session is followed by
writing its file into `powershell.toml`. `PromptMonitor.Follow` takes a
`SurfaceLine` as well as a snapshot: a node on this machine or another,
stated as a cmdlet states it, so the session's prompt can follow the node
that gathers its cluster's view and show the cluster
(`[Xmip.PowerShell.PromptMonitor]::Follow([Xmip.Surface.SurfaceLine]::new($null,
$null, $null, 'xmip-<node>'))`).

The executable reads the same file: `xmip show xmip:///<cluster>` from the cli's
build directory answers with the same figures, because its `cli.toml`
ships pointing at the same snapshot (ADR-0052, amendment 2026-09-18).

## Runtime

Compiled by the .NET 11 SDK, targeting net11.0. The SDK is the estate's;
the target framework belongs to whoever loads the assembly (ADR-0014,
amendment 2026-08-30), and this one loads into pwsh 7.7, the floor, which
hosts .NET 11 (amendment 2026-11-02). Until then it targeted net10.0, the
runtime pwsh 7.6 hosted. It compiles against `Microsoft.PowerShell.SDK`,
PowerShell 7's own surface, and takes nothing of it into the output: pwsh
provides it.

## Dependencies

`Xmip.Abi` from xmip-core-abi and `Xmip.Surface` from xmip-core-operate,
with its Operate model beneath it, referenced by project path inside the
composed estate (ADR-0014, amendment of 2026-09-09; ADR-0052, amendment
2026-11-16), and nothing
else. No Xmip Rust crate is referenced, and none may be — the same test the
cli states: that this project compiles without a single Xmip source file is
the proof the boundary works (ADR-0012 clause 2).

## Not this repository's

- Not the estate tooling. `Xmip/Xmip.psd1` in the platform repository lands
  commits and reconciles repositories; this operates a running Xmip. Their
  commands must not collide. The estate tooling uses this module and keeps no
  rule of its own: where it reads a node's declared capability or a published
  snapshot it builds this module into a directory of its own session and
  calls `Xmip.Surface` through it (ADR-0052, amendment 2026-09-24).
- Not a runtime, and holds no execution state.
- Not a competing prompt framework: it preserves and invokes the prompt that
  was installed before it.
- Not a drive. A PowerShell provider over the scope tree was proposed on
  2026-09-12 and declined on 2026-09-14 (ADR-0052): no record asks for one,
  and a provider is the drifting surface ADR-0014 warns against. Objects on
  the pipeline are the PowerShell shape here.

## Verification

`dotnet build`, then `Invoke-Pester -Path ./tests`. The build is the
estate's C# gate: `Directory.Build.props` and `.editorconfig` are the ones
the cli, the GUI and the template carry — the latest language, every
analyzer rule at the preview level (`preview-all`; three style rules off in
`.editorconfig`, each with its reason), warnings as errors, code style
enforced in the build, documentation generated, packages restored from the lock file — and the csproj sets only
what is the module's own. Eighty-four tests, all
of them the PowerShell shape: the manifest and the exports agree, every verb is
approved, every object a cmdlet emits has a table view, the two acts carry
`-WhatIf` and no start, stop or restart exists, the cmdlets emit objects, read
the surface the line names and follow it until stopped, a failure
and an act land as audit records, the configuration document ships beside
the module, and the prompt paints the
color the runtime names for a mood. The file is singular, `*.Test.ps1`, the
name `Test-XmipDotnetModule` discovers; until 2026-09-27 it was plural and
never ran. How a rate is written and what a stage counts are `English` and
`ScopeTree`'s, and the rate itself `FigureWatch` and `FigureFlow`'s, tested
once in `Xmip.Surface.Test`. The rules beneath them — which surface
wins, what a wildcard selects, what a status means, whether a module
conforms — are tested once, in `Xmip.Surface.Test` and `Xmip.Abi.Test`, and
the runtime's own — containment, the stage words, a mood's word, color and
order — once in Rust, where they are written; the module's build carries the
runtime library the rules are called in. The binding's
agreement with `xmip_module.h` — every status the header defines, its name,
which are retryable and which terminal — is tested once, in `Xmip.Abi.Test`
beside the binding (ADR-0014, amendment of 2026-09-09); the copy this
repository carried until 2026-09-14 tested the same assembly against the same
header and is gone.

`Get-XmipModuleDescriptor` against a conforming module is the same first
conformance rule the cli's probe exercises.

**The suite builds into a temporary directory and imports from there.** A
loaded binary module locks its own assembly: on 2026-09-03 a `dotnet build`
here failed ten retries because a pwsh session opened the day before still held
`bin/Debug/net11.0/Xmip.PowerShell.dll`. Testing out of `bin/` would make every
test run do that to the next build. The repository's own output is never
loaded.

The decisions that shape this are ADR-0014 (the operator surfaces), ADR-0027
(the operator boundary), ADR-0052 (one model every surface renders) and
ADR-0012 (the module boundary); the ABI it calls, through
`xmip-core-operate`, is `xmip-core-abi`'s. Until
2026-09-14 an `ARCHITECTURE.md` beside this file said the same things a
second time; ADR-0020 clause 1 is one document per subject, and this is it.
