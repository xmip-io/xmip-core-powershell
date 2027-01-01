# xmip-core-powershell

The PowerShell operator surface: cmdlets that read and act on a running
Xmip and emit objects, and a live Xmip segment in the interactive prompt. A
surface module (ADR-0011, ADR-0012 clause 11) among the operator surfaces
ADR-0014 names. Its state is `maturity = "scaffolded"` in `architecture.toml`.

Every cmdlet calls the runtime through the C application binary interface
(ABI): the binding is `Xmip.Abi`
in xmip-core-abi, and what calls through it is `Xmip.Operate` and
`Xmip.Surface` in xmip-core-operate, the same the GUI hosts use. The
command line, `xmip`, reaches the same rules Rust to Rust, so a cmdlet, a
screen and `xmip` cannot disagree (ADR-0014, amendment 2026-08-26). This
repository adds only the PowerShell shape: approved verbs, objects on the
pipeline, `-WhatIf` and `-Confirm` on every act, and a table view for every
object.

## The cmdlets

One cmdlet for each noun (ADR-0014, amendment 2026-09-15). An action on an
object belongs to the object's type, not to the cmdlet that found it
(ADR-0052, amendment 2026-12-09): the Get- cmdlets only find objects, and
`Invoke-XmipAction` takes any type's action on what they emit, the action a
parameter. A new action on a known type is a new `-Action` word, never a new
cmdlet or a switch on a Get- cmdlet.

| Cmdlet | What it does | `xmip` |
| --- | --- | --- |
| `Get-XmipAbi` | The two boundaries this build speaks (`AbiBoundaries`) | `abi` |
| `ConvertFrom-XmipStatus` | What a status code means (`StatusMeaning`) | `status` |
| `Get-XmipModuleDescriptor` | Loads a module library and says whether it conforms, the runtime loader's answer through `xmip_module_probe_v1` (`ModuleProbed`) | `probe` |
| `Test-XmipNodeConfiguration` | Checks a node's configuration or a `cluster.xmip` without starting it (`ConfigurationVerdict`) | `validate` |
| `Get-XmipHealth` | Health at and beneath a scope (`HealthRecord`) | `health` |
| `Get-XmipScope` | The drill: a scope's rows, worst first; the Messages that failed; the Journeys paused at a breakpoint, and one opened (`ScopeItem`, `XmipFailedMessageRecord`, `XmipPausedJourneyRecord`, `XmipOpenedJourney`) | `list`, `show`, `message`, `debug` |
| `Suspend-XmipScope`, `Resume-XmipScope` | Pause and resume everything at and beneath a scope (`ScopeOperation`) | `pause`, `resume` |
| `Get-XmipSubscription` | The Subscriptions (`SubscriptionRecord`) | `subscriptions` |
| `Get-XmipEventSubscription` | The Event subscriptions (`EventSubscriptionRecord`) | `event-subscriptions` |
| `Get-XmipDeadMessage` | Each node's Dead Message Queue (`XmipDeadMessageRecord`) | `dead-messages` |
| `Get-XmipInstance` | The Instances of each Work Process, and the Messages that failed in its queue | `instances` |
| `Invoke-XmipAction` | Takes an action of their type on the objects piped in: a Message's Replay, a Journey's Resume or Dismiss, a Subscription's Pause, Resume or Debug, an Event subscription's Pause or Resume, an Event subscription's Remove (`ObjectActed`) | — |
| `Set-XmipSecret` | Sets a secret through a node, or lists them, never a value | `secret` |
| `Get-XmipBreakpoint`, `Set-XmipBreakpoint`, `Remove-XmipBreakpoint` | The breakpoints of a cluster's debugger, one set, one removed (`BreakpointRecord`) | `debug` |
| `Enable-XmipDebugger`, `Disable-XmipDebugger` | Activates and deactivates it; deactivated, every paused Journey goes on (`ObjectActed`) | `debug` |
| `Get-XmipReport` | Every Report, and a Report whose Quest probes a configuration | `report` |
| `Get-XmipAudit` | What every Xmip program audited, and its chains verified | `audit` |
| `New-XmipCertificate`, `Get-XmipCertificate` | A person's and a node's certificate, the cluster's authority, and a certificate carried across an air gap | `certificate` |
| `Get-XmipDatabaseScript` | The scripts that upgrade each database on a server | `database` |

There is no Start-, Stop- or Restart-XmipScope: the operator boundary has
no such call, because the thing that watches must not be able to stop the
thing it watches (ADR-0027 clause 5). No cmdlet designs a Location or a
Port: that is `cluster.xmip`'s, edited in the VS Code designer.

The public contract is the cmdlet names and the shape of the objects they
emit. Both are pre-alpha and unstable, but they are objects, so a caller
filters and compares rather than parses.

## Which Xmip a cmdlet reads

Every cmdlet that reads a node — `Get-XmipHealth`, `Get-XmipScope`,
`Suspend-XmipScope`, `Resume-XmipScope`, `Get-XmipSubscription`,
`Get-XmipEventSubscription`, `Get-XmipDeadMessage`, `Get-XmipInstance`,
`Invoke-XmipAction`, `Set-XmipSecret`, `Get-XmipBreakpoint`,
`Set-XmipBreakpoint`, `Remove-XmipBreakpoint`, `Enable-XmipDebugger` and
`Disable-XmipDebugger` — takes `-Remote`, `-Local` and `-Snapshot` as `xmip`
takes `--remote`, `--local` and `--snapshot`, in the same order: a node's
operate address on another machine, then a node's local endpoint on this
one, then one cluster's published snapshot, then `powershell.toml` beside
the module. The precedence is the runtime's one rule
(`operate::surface::choice`, asked through `SurfaceChoice.Stated` in
`Xmip.Surface`). What each source answers, and that a snapshot is never
acted on, is the table *What each source answers* in
`module/core/operation/operate/README.md`.

- **Local**: the node on this machine whose `[operate] local` names that
  endpoint, over gRPC on a named pipe on Windows and a Unix domain socket
  elsewhere. No certificate: the operating system proves to the node which
  user the session runs as, and the node takes every act as that user. On
  Linux and macOS the socket is in its node's folder in `/run/xmip` or
  `/var/run/xmip`, or in the folder `XMIP_RUNTIME_DIRECTORY` names for a node
  no service manager started, which this session must name as the node's
  did (ADR-0014, amendments 2026-10-13 and 2026-11-15).
- **Remote**: a node at its operate address, `host:port`, over gRPC inside
  Xmip's mutual Transport Layer Security (TLS) always, presenting the
  certificate `Certificate` and
  `PrivateKey` name and taking the node only where its certificate reaches
  `TrustAnchor` (else `XMIP_CERTIFICATE`, `XMIP_PRIVATE_KEY` and
  `XMIP_TRUST_ANCHOR`; ADR-0014, amendment 2026-10-12; ADR-0063). The node
  takes an act as the subject of the certificate presented.
- **At a node that gathers its cluster's view**, a node declaring the
  monitoring role, `-Local` and `-Remote` answer for the whole cluster, and
  each record's `Source` says who gathered it and how many of its nodes it
  reached, in the runtime's words. Which kind of node it is, its answer
  decides, never its name.
- **One reading an answer**: a cmdlet asks the node once, as `xmip` does,
  and answers every record it writes from that reading
  (`ListenerOperator.Hold`); `-Follow` reads again each time the node tells
  of a change. Until 2026-12-09 a cmdlet fetched the node's publication
  again for each record, and `Get-XmipHealth -Local` took seconds for a
  cluster `xmip health` answers in a third of one.

`-Library` names the runtime library a cmdlet calls the runtime through,
else `XMIP_RUNTIME_LIBRARY`, else the library beside the module; it chooses
no surface. The module reads its own document and audits through that
library, so an import with none, neither in the variable nor beside the
module, is refused in words that name the library looked for and
`Build-XmipRuntimeLibrary`, which makes it. A `-Scope` may be a wildcard over the scopes that exist,
`Get-XmipHealth -Scope 'xmip:///CL1/node/RX*'`, selected by the runtime's
one rule: each topmost scope it names is answered in turn and none is
rolled up with another, and a pattern that names nothing is a
non-terminating error that says REFUSED, the pattern and what there is.

**`-Follow` keeps answering**, as `xmip --follow` does: `Get-XmipHealth
-Scope <scope> -Follow` and `Get-XmipScope -Scope <scope> -Follow` write the
answer now, then again each time the publication advances and the answer
changed, until Ctrl+C (`SurfaceFollow` in `Xmip.Surface`).

**Every act is asked at the door** of the node the module reaches: written
to Xmip Storage with who asked, and taken by the node that owns what it acts
on (ADR-0014, amendment 2026-11-13). A taken act emits its record with
`Outcome` `Taken`; one that node has not taken yet emits it `Asked`, with a
warning carrying the node's sentence: it takes it as soon as it runs, and
the act never expires. A refused one is an error carrying the sentence. One
sent to a node that was lost before it answered emits its record `Uncertain`,
with an error, `XmipActUncertain`: it may have been done, Xmip never sends it
again, and its object's state is checked before it is repeated. The audit
keeps it as `Execute`, a warning whose `outcome` is `uncertain`.
Every act over `-Snapshot` is declined in one sentence: `Invoke-XmipAction`
refuses it once, up front, as one error (`XmipActionDeclined`) whose target
is every object piped in, asks no confirmation and sends nothing, with
`-Confirm:$false` as well; under `-WhatIf` it says the sentence as a
warning. It reads what the surface says it takes
(`IOperatorSurface.Declines`), never its kind. `-Who` names who
acts, else the user the session runs as (`ScopeOperation.Who`, the rule
`xmip --who` and the GUI follow); over `-Remote` the node takes the act as
the certificate's subject, over `-Local` as the user the session runs as,
only where the role its `[operate]` grants may act (ADR-0009).

## Health and the drill

`Get-XmipHealth -Scope <scope>` emits each `HealthRecord`, with `From` and
`To`, where its work came from and went (ADR-0052, amendment 2026-11-11);
`Cluster`, the cluster's short name as every surface shows it, and
`ClusterTitle`, what its tooltip carries (ADR-0028, amendment 2026-11-28);
and `Source`, where it was read.

`Get-XmipScope -Scope <scope>` emits the `ScopeItem` rows `xmip show` and
`xmip list` render: the cluster when no scope is named, and
`-Scope xmip:///CL1/*` the level beneath it, worst first. Each row's
`Worst` is the next scope on the way to the cause; a node's own row has its
`Purpose`, each role it declares with its meaning, a line each
(`node::NodeRole::purpose`; ADR-0056, amendment 2026-11-13). Beneath a
row's six figures stands its `Pressure`, the pressure on what a node bounds,
on one line as `xmip list` says it (`English.Pressure`; ADR-0076 clause 5);
its `Published` lists each figure as a `PressureFigure` with its `Word`,
`Figure` and `Meaning`, the runtime's words a screen gives as the figure's
tooltip. A row's `MoodMeaning` says what its mood means
(`observe::Health::meaning`).

`Suspend-XmipScope -Scope <scope> -Who <name>` and `Resume-XmipScope -Scope
<scope>` pause and resume everything at and beneath a scope and emit the
`ScopeOperation` `xmip pause` renders. The node the scope is on takes the act
at its door, as it takes a Subscription's pause: a paused scope takes no new
work until it is resumed (ADR-0014, amendment 2026-12-09). The operation's
`Outcome` says what came of it: Taken, Asked (a warning: the node had not
taken it yet), Refused (an error, with the node's reason) or Uncertain (an
error: it may have been done); a snapshot
refuses both acts.

Some records a node publishes for an operator:

- **Storage**: `Get-XmipHealth -Scope 'xmip:///<cluster>/node/<node>/storage'`
  says which Storage the node uses and whether it answers: Fine, or Done
  where no Storage node answered; for each standby whether its primary says
  it follows it now; on a Storage node, whether it is the primary or a
  standby (ADR-0056, amendments 2026-10-22 and 2026-11-22). Beneath it,
  `…/storage/*`, each database's schema version.
- **Membership**: `Get-XmipHealth -Scope 'xmip:///<cluster>/node/*/membership'`:
  Working until the node's row is in Xmip Storage, Fine with since when it
  is a member, where it answers and the save it runs, Stressed where that
  save is not its peers', and Done where a later start of the node is its
  member (ADR-0056 and ADR-0031, amendments 2026-11-13 and 2026-11-20).
- **Large Messages**: a Location's record,
  `Get-XmipHealth -Scope 'xmip:///<cluster>/node/<node>/*ReceiveLocation/*'`
  for every Receive Location beneath a Receive Port or not, ends its
  `Evidence` with `takes large Messages` where its Location and Port say
  `allow_large_message` (ADR-0018, amendment 2026-12-03).

## The Messages that failed

A Send Port's row, at `<node>/SendPort/<Port>`, says in its evidence how many
failed Messages wait in its queue and the last that failed and why
(runtime-model.md section 13; ADR-0013).

```powershell
Get-XmipScope -Scope <cluster, node or Send Port scope> -FailedMessage -Offset <place> -Limit <count>
Get-XmipScope -Scope <cluster, node or Send Port scope> -FailedMessage | Invoke-XmipAction -Action Resume|Dismiss -Who <name>
```

The first emits each as a `XmipFailedMessageRecord`: its Journey, Send Port,
place and why, read from Xmip Storage where the node runs in the process, or
the oldest its publication carries (`[tuning] failed_window` of each Port, a
hundred by default); `-Verbose` says each Port's count and where its next
page starts. Read from Xmip Storage, `-Offset` is a place in the Port's
index of failed Messages; read from a publication it is a place in the
Port's queue, and no next page follows. An answer that lists none emits
nothing and no error. A surface that cannot list them — no node reached, no
runtime loaded, no publication read yet — writes the non-terminating error
`XmipFailedMessagesNotListed`, saying `NOT LISTED:`, and one that asked and
Xmip Storage did not answer writes `XmipFailedMessagesUnanswered`, saying
`FAILED:` in the runtime's words: the sentences `xmip message` says.

A failed Message is a Journey, and Resume and Dismiss are the Journey
type's actions, taken by `Invoke-XmipAction` on each failed Message piped
from `Get-XmipScope -FailedMessage` or `Get-XmipInstance -FailedMessage`, by
its node and Journey. Resume sends it again, its tries begun anew; Dismiss
writes it Dismissed and takes it out of its Port's queue. A Message that
failed at a Work Process is acted on at the node that runs it: Resume takes
its turn again from where its Instance stood, Dismiss ends the Instance.
There is no Retry.

## Subscriptions, Event subscriptions and the Dead Message Queue

```powershell
Get-XmipSubscription -Pattern <pattern> -Location <scope> -Name <subscription> -Sort <column> -Descending
Get-XmipSubscription -Location <node scope> -Name <subscription> | Invoke-XmipAction -Action Pause|Resume -Who <name>
```

`Get-XmipSubscription` lists the Subscriptions the cluster's nodes route by
(ADR-0013, amendment 2026-09-30): each `SubscriptionRecord` with its name,
node, Xmip Application, filter, destination, state, who paused it, what it
picked up and what it holds. Paused, the Messages it matches are held in
the Ledger, counted and not picked up, and a pause survives a restart of the
node; resumed, it picks up what it held, oldest first. There is no
Remove: a Subscription is added and removed in the TOML of the Xmip
Application that draws it.

```powershell
Get-XmipEventSubscription -Pattern <pattern> -Location <scope> -Id <n> -Sort <column> -Descending
Get-XmipEventSubscription -Location <node scope> -Id <n> | Invoke-XmipAction -Action Pause|Resume|Remove -Who <name>
```

`Get-XmipEventSubscription` lists the Event subscriptions the cluster's
nodes hold (ADR-0065, amendment 2026-09-29): each `EventSubscriptionRecord`
with its number, subscriber, cluster, node, action, state and its queue's
counts. An Event subscription hands Events to a Party and picks no Message
up. Its node is the one its subscriber connected to; it hears the matching
Events of every node of the cluster (amendment 2026-10-02), and a member a
node does not hear is written as a warning, one line each — `RX1: not
hearing <node> since <time>: <why>` — so no Event is missing silently. An
action on one is asked at a node's door like every other, and today the
node refuses it, since the hub that holds an Event subscription is another
process's (open problem 303).

```powershell
Get-XmipDeadMessage -Pattern <pattern> -Location <scope> -Message <id> -Sort <column> -Descending
Get-XmipDeadMessage -Location <node scope> -Message <id> | Invoke-XmipAction -Action Replay -Who <name>
```

`Get-XmipDeadMessage` lists what each node's Dead Message Queue keeps
(ADR-0052, amendment 2026-10-01): every accepted Message no Subscription
matched, the oldest first. Each `XmipDeadMessageRecord` has its node, the
Message's identifier, its place in the queue, the Receive Location it
arrived at and when, and its gate verdicts, promoted properties and every
Subscription's decline as name and value pairs, which `Format-List` shows.
Replay, once a Subscription is added or fixed, routes the Message again
against the node's Subscriptions of now, creates a Journey for each match and
takes it out of the queue; a Message that still matches nothing stays, and
the Replay is refused in words.

A listed record pipes into `Invoke-XmipAction` by its Node and Name, Id or
Message. Which records a call selects is the runtime's query, the one
`xmip` and the GUI's views ask.

## Actions

```powershell
<any listing above> | Invoke-XmipAction -Action <action> -Who <name> -WhatIf -Confirm
```

An action belongs to the type of an object (ADR-0052, amendment
2026-12-09), declared once by the runtime: a Message's Replay, a Journey's
Resume and Dismiss, a Subscription's Pause, Resume and Debug, an Event
subscription's Pause, Resume and Remove. Tab offers every action's name,
read from the runtime. `Invoke-XmipAction` collects what is piped in and
acts on each type apart: it previews the action — per object whether it
applies and, where not, why, such as a Pause of a Subscription already
paused — and `-WhatIf` says the preview's sentence while `-Confirm` asks
it, the impact High, so it asks unless `-Confirm:$false`. The objects it
applies to are asked in one call, each node once with every object of its
own, each carrying the state it was found in. The node that owns an object
checks the role (only the Operator acts), checks the object is still what it
was found as and refuses it where it is not, nothing done, and acts,
audited there per object with who acted. One `ObjectActed` per object comes
out, in the order piped in: its node, target, type, action, outcome (taken,
asked, refused or uncertain) and what was said. An object grayed, refused or of a type
that does not declare the action is also written as a non-terminating
error: `XmipActionGrayed`, `XmipActionRefused`, `XmipActionUndeclared`;
input no action belongs to, `XmipActionNoObject`.

## A Work Process's Instances

```powershell
Get-XmipInstance -WorkProcess <name> -Location <a step of an Instance's URI> -Instance <id>
Get-XmipInstance -Kind <work-process|receive-location|send-location>
Get-XmipInstance -Sort <name|state|started|duration> -Order <ascending|descending>
Get-XmipInstance -FailedMessage
```

`Get-XmipInstance` lists the Instances of each Work Process, Receive Location
and Send Location (runtime-model.md section 22; ADR-0066, amendments 2026-11-25
and 2026-12-09), the newest twenty of each that a node publishes: each
`WorkProcessInstanceRecord` with its node, its `Kind` and its Definition and
identifier, named by its complete Xmip URI, its `Uri` — the cluster, the
node that runs its Definition, a Location's Port, the Definition by its
kind and name, then its identifier,
`xmip:///<cluster>/node/<node>/SendPort/Billing/SendLocation/BillingHttps/Instance/0198…`,
as every surface names it — and its `UriSteps`, each step with its `Kind`,
its `Shown` words, its `Uri` and its `Title`, what the step is, which a GUI
shows as the step's tooltip; any step's `Uri` is a `-Location` that lists
every Instance at or beneath it (ADR-0066, amendment 2026-12-09), the
table showing the URI and the opened list it and each step; its state (running,
waiting, failed, dismissed or completed), what it waits for and until when,
each Correlation it holds a key in, why it failed and the Journey whose turn
failed it, its own values, its path — `Path`, each step a Message of it took,
`PathShown`, each step's node by its name, `RX1 › WP1 › TX3`, and
`PathTitle`, each step in words, which the opened list writes one to a line
with when, the Message and the URI of the Definition that took it, each
step's `Said` — `sent by Billing through BillingHttps on TX3`, a send by its
Send Port and the Send Location it went out through — and `Uri`; and its
history of Messages; when it
started and stopped and how long it ran, `Started`, `Stopped`, `Duration`
and `DurationSaid`, the table showing when it started and how long. They
come newest started first; `-Sort` orders them by `name` (kind,
Definition), `state`, `started` or `duration` instead, a time greatest first
and a word ascending unless `-Order` says, the identifier only breaking a
tie (ADR-0066, amendment 2026-12-08). `-Kind` lists one kind alone. A
column or a kind not taken is refused, `XmipInstanceQueryRefused`, and an
Instance asked for and not listed is
refused in words. `-FailedMessage` emits each
`XmipFailedMessageRecord` that failed in a Work Process's queue. An Instance
takes no act of its own: the Message that failed it is a Journey, resumed or
dismissed by `Invoke-XmipAction`, for example
`Get-XmipInstance -FailedMessage | Invoke-XmipAction -Action Resume`. Which Instances a
call selects is `operate::surface::instance_query`'s, through
`WorkProcessInstanceQuery` in `Xmip.Surface`.

## Secrets

```powershell
Set-XmipSecret -Name <name> -Kind password|key|certificate -Value <secure string> -Location <node scope>
Set-XmipSecret -Name <name> -Kind key|certificate -Path <file> -Location <node scope>
Set-XmipSecret -List -Location <node scope>
```

A secret is what a Location presents to the party it connects to, named by
its `secret = "<name>"` (ADR-0019, amendment 2026-10-29). `Set-XmipSecret`
sets it through the node `-Location` names, the one the surface reaches
where omitted, with `-WhatIf` and `-Confirm`, and emits the
`SecretOperation`; `-Path` reads a key's or a certificate's PEM. The node
keeps it in the Xmip Administration Database, sealed, and a Location naming
it presents it as it next connects; the act is admitted by role and audited
with the name, never the value. `-List` emits each `SecretRecord` — name,
kind, when and by whom it was set — and never a value: no surface reads one
back out.

## The debugger

```powershell
Enable-XmipDebugger -Location <cluster or node scope> -Who <name>
Set-XmipBreakpoint -Scope <cluster>/subscription/<name> -Expression <Expression>
Get-XmipScope -PausedJourney
Get-XmipScope -PausedJourney -Id <id> -Section <n> -Page <n>
Get-XmipScope -PausedJourney | Invoke-XmipAction -Action Resume -Who <name>
Get-XmipBreakpoint | Remove-XmipBreakpoint
Disable-XmipDebugger
```

While the debugger of a cluster is active, a Journey that reaches a
breakpoint pauses before its Subscription's destination takes it, its place
kept, until it is resumed, at any node of the cluster. A paused Journey
opened, an `XmipOpenedJourney`, holds its Message's Context, properties and
Sections and a page of one Section's content, and is a Developer's to read.
Setting a breakpoint and every act is an Operator's. A Subscription's own
`Invoke-XmipAction -Action Debug` sets one on it in one step.

## Reports

A Report presents existing data; a Quest probes for data to present in a
Report (ADR-0072, amendment 2026-11-10).

```powershell
Get-XmipReport -Name <name>
Get-XmipReport -Name <name> -Configuration <path> -Node <node> -Parameter <choice> -Row <name>
Get-XmipReport -Name 'Permission, Firewall & Proxy' -Configuration <path> -Node <node> -Publication <path>
```

The first emits a `ReportEntry` for every Report, Xmip's own and every one a
module adds, or the one named: its `Kind` and its kind's `Words` — *Report*,
presenting data that already exists, or *Probing report*, presenting what a
Quest probes first — whether it is `Available`, what to `Expect` (*last
probe took 4 ms*, *not probed yet* or *not yet available*), whether the
runtime `Opens` it, and, for a quick one another cmdlet presents,
`PresentedBy`, that cmdlet.

The second opens a Report the runtime opens on a node's configuration, or
a cluster's `cluster.xmip` sliced for `-Node`, reading it or probing it with
a Quest, and changes nothing (amendment 2026-12-09). It emits the
`ReportProbed` — `Done`, *read* or *probed*, its `Tally`, a `ReportCount`
per state, its `Row` and `Detail`, what a row and its detail are called,
and `Rows`, a `ReportRow` per item — or with `-Row` that row in full, a
`ReportFull`, with what is behind it and the actions that close it. The
Permission, Firewall & Proxy Report takes no `-Parameter` and says what is blocked and
why: the third emits a row per crossing every node of the cluster's file
makes or accepts — open or blocked, by the firewall the file names beside
it, by the proxy settings — the file the cluster's file names in
`[environment] proxy`, standing in for the infrastructure's, and each
node's own `[proxy]` — or by both, its cause the firewall's word beside
the proxy's (ADR-0072, amendment 2026-12-10; ADR-0079) — and how often
Xmip attempted it, how often it was refused and when last, counted from
the publication `-Publication` names, a node's own or its cluster's
gathered one, read and handed to the runtime as its text. Without a
publication no crossing attempts are counted. Dependency uses the publication
for deployments and traffic. Capacity and Throughput and latency read the
selected node's measurements from it or ask the local node if omitted. A file
that cannot be read is refused, `XmipPublicationUnread`. A crossing opened
in full with `-Row` that goes through a proxy is probed through it, an
inspecting proxy's certificate flagged. The full row shows any explicit
Send Location destination port. The same port takes precedence over the
protocol default in both proxy bypass checks and tunnel probes.
Tab offers the names,
the choices and the rows from the runtime's answer, quoting one that holds
a space. The Regulation Report's choices are the regulations, each a
module of its own (ADR-0072, amendments 2026-12-08 and 2026-12-09):
`GDPR`, `PDL`, `CLOUD Act`, `e-Evidence`, `Data Act` and `AI Act`; the
laws that reach what a provider holds, `FISA 702`, `FISA`,
`Executive Order 12333`, `National Security Letters`,
`Investigatory Powers Act`, `National Intelligence Law`, `Yarovaya Law`,
`Assistance and Access Act` and `IT Act`; the European Union's, `NIS2`,
`DORA`, `eIDAS`, `EHDS` and `EUCI`; Sweden's, `Säkerhetsskyddslagen`, `KSF`
and `Bokföringslagen`; and any a module adds. What is behind a requirement
is a Location, a Stream, a setting or a record of Xmip's own, such as
`ADR-0045`. The Security, Resilience and Dependency Reports read a
`cluster.xmip` whole, still opened with `-Node`: a row per node with its
identity contexts and ADR-0022's clauses 3 and 4, a row per part of the
cluster with its single points of failure, and a row per Xmip Application
with what it connects and every gap in it; a node's own configuration
they refuse. A quick or not yet available Report given
`-Configuration` is refused before the file is read, and a name, a choice
or a row that is none is refused in the runtime's words. Each opening is
audited by the runtime under program `Xmip.PowerShell`: a probe as
`quest.probe`, a read as `report.read`. The
list and every answer are the runtime's (`xmip_operate.h` section 25,
through `ReportCatalog` in `Xmip.Surface`); a remote build of the runtime
refuses it in words.

## Certificates

The rules and the files are the runtime's, through `Xmip.Surface`, the same
`xmip certificate` uses. Every act asks with `-WhatIf` and `-Confirm`, takes
`-Library`, overwrites nothing and is audited.

- **A person's certificate** for reaching a node's operate listener
  (ADR-0034, amendment 2026-10-15): client authentication alone, its
  subject `CN=<person>`, which is the caller the listener proves and grants
  the role its `[operate]` lists with that subject.
  `New-XmipCertificate -Operator <person> -Path <folder>` makes a fresh key
  and a request as `operator.key` and `operator.csr` and emits an
  `OperatorRequested`. `New-XmipCertificate -Request <request> -Configuration
  <node configuration> -Path <chain>` signs it by the authority that
  configuration's `[provision.operator]` names and emits an
  `OperatorSigned`; the configuration is the node's signed slice, so one
  edited by hand is refused (ADR-0031, amendment 2026-11-19). Running the
  signing is the approval, out of band. The key is written by the runtime as
  a private file and never held in the session's memory (`xmip_operate.h`
  section 19).
- **A node's certificate**: `New-XmipCertificate -Node <node> -Cluster
  <cluster> -Authority <folder> -Name <name>, <name> -Path <folder>` issues a
  fresh key and a certificate for server and client authentication from the
  cluster's authority kept in that folder, made there where none is, written
  as `node.pem`, `node.key` and `anchors.pem`, and emits a `NodeCertified`
  (ADR-0015, amendment 2026-10-21; section 22).
- **The cluster's authority**, the premises' own Automatic Certificate
  Management Environment (ACME) service (ADR-0034,
  amendment 2026-10-22; section 23): `New-XmipCertificate -Authority
  <folder> -Cluster <cluster> -Publish <url>` sets it up and records the
  plain-HTTP address its revocation list and certificate are fetched from.
  `Get-XmipCertificate -Authority <folder>` reads it and every certificate
  it signed (`AuthorityState`, `AuthorityRecord`), and acts on it with
  `-Serial <serial> -Revoke -Reason <word>`, `-Export <file> -Format
  Pem|Der|Crl` or `-Backup <folder>`. `Get-XmipCertificate -Path <file>`
  says whether a certificate's renewal is due (`CertificateStanding`).
- **Across an air gap**: on the node, `New-XmipCertificate -Node <node>
  -Name <names> -Path <folder>`, with no `-Authority`, writes `node.next.key`
  and the request `node.csr` (`CarriedRequest`); where the authority is
  kept, `New-XmipCertificate -Request node.csr -Authority <folder> -Name
  <names> -Path <file>` signs it (`CarriedSigned`); back on the node,
  `New-XmipCertificate -Import <chain> -Path <folder>` checks it and makes it
  the node's (`CarriedImport`).

## Database scripts

`Get-XmipDatabaseScript -Server <postgresql|mssql|mariadb> -From <version>`
emits a `DatabaseScript` — its `Name`, `04-<domain>-upgrade-<from>-<to>.sql`,
and its `Text` — for each Xmip database on that server: the difference
between the schema version the databases hold and this build's, or `-To`
(ADR-0015, amendment 2026-10-20). An upgrade only adds tables, columns and
indexes, and the version it reached; IT runs each as the schema's owner, as
`deploy/database/<server>/README.md` says. `-Path` writes them into a
folder, under `-WhatIf` and `-Confirm`, and overwrites nothing. An upgrade
that is none — before the first release, every one — is refused in the
runtime's words (`xmip_operate.h` section 20, through `DatabaseScripts` in
`Xmip.Surface`).

## Reading a test run

`Get-XmipHealth` reads the selected cluster's published health. The scope
segment for `HeavyPayload` is `heavy-payload`. The prompt stays at the
cluster when a single scenario is present. To start or select tests, use
the repository's test module. Its `-Test HeavyPayload` selects the scenario,
`-LoadBytes` sets its main payload size and `-Stress` selects Normal, Brutal,
Chaos or Panic. The default roll uses Chaos.

## The prompt

Imported into an interactive shell, the module adds a compact, colored
segment to the prompt already installed, where posh-git puts a
repository's state — after the path and before the closing `>`:

```text
~/Xmip [main ≡] [CL1 ≡ R:12 P:11 S:10]>
```

R, P, S and F are rates per second, though none says `/s` (the owner,
2026-09-20: *the Xmip Prompt does not need /s spelled out*): R, P and S are
what the receive, process and send stages move — Streams, Journeys and
Messages, each on its own stage (`IOperatorSurface.MessagePath`) — between
the last two publications (`FigureFlow`), never a total since the node or
the roll began. `R:0` says stalled, which a rising total never could. T shows
the current number waiting for retry, even on the first observation. It disappears
when the queue drains. F shows the failure rate once failures have been recorded. A rate is kept short in K, M and G, `R:5.3K`, by the one
ladder `English.Moving` writes. A dash, in gray, stands for a figure not
published, and for every rate until there have been two publications: *not
known yet* never reads as *stalled*.

It wears posh-git's clothes, in posh-git's order (the owner, 2026-09-18):
yellow brackets; first what the prompt is at — the node's name where it
follows one node, the cluster's short name where it follows a cluster, a
node that gathers its cluster's view among them, read from what every
published scope shares and never from a name — in the color of the worst
stage; then posh-git's `≡`, in cyan, when every stage is fine and nothing is
retrying or failed; then the rates. No mood is spelled out; the color
carries it, the one the runtime names for the mood (`English.Color`,
ADR-0041) painted in the console's nearest: cyan for Fine, yellow for
Paused, Working and Stressed, red for Exhausted, Done and Holding, gray for
a stage with nothing on it. T is yellow and F red. A rate of a thousand or
more is painted by which way it moved since the last publication: dark
yellow where it rose, magenta where it rose by a tenth or more, dark cyan
where it fell, blue where it fell by as much; the letter keeps the mood's
color.

The prompt follows what `powershell.toml` beside the module states, with
the same `[Xmip]` keys as the GUI hosts and the executable — `Surface =
"local" | "snapshot" | "remote"`, `Local`, `Snapshot`, `Address` and the
certificate keys — and never guesses (ADR-0052 clause 3). With no surface
named it shows nothing, as posh-git shows nothing outside a repository; a
document that names a surface this build does not know shows `[Xmip
misconfigured]`. A background observer follows the `Xmip.Surface` change
stream and keeps the segment in memory; the prompt itself makes no runtime
call, reads no file and waits on nothing. It composes with posh-git and
other prompt providers, and restores the prompt it found when the module is
removed.

`Start-XmipTest` tells the prompt in its session which snapshot its roll
publishes (ADR-0052, amendment 2026-09-18). Where a session was told of
more than one cluster, the segment follows one and says how many it is not
showing, in gray: `[<cluster>+1 R:1.2K P:240 S:238]` (amendment
2026-09-20). `PromptMonitor.Follow` also takes a `SurfaceLine`, so the
prompt can follow a node, such as the one that gathers its cluster's view:
`[Xmip.PowerShell.PromptMonitor]::Follow([Xmip.Surface.SurfaceLine]::new($null,
$null, $null, 'xmip-<node>'))`.

## What it audits

The module audits as program `Xmip.PowerShell` through the audit
capability, reached through the runtime's library (ADR-0062; `ModuleAudit`
over `ProgramAudit` in `Xmip.Surface`). Every cmdlet derives from
`XmipCommand`, which records, once for all of them:

- every error a cmdlet writes or ends on, and every exception that leaves
  it, as a `Failure` whose action is the cmdlet's name, with its bound
  parameters, the user, and the error's identifier, category and target as
  properties (`ProgramAudit.Properties`);
- for every act — a scope's pause and resume, every action
  `Invoke-XmipAction` takes, one per object, a secret set and every
  certificate act — its `Begin` and `Finished`, with its target and result.

The prompt records what it cannot show as action `prompt`: a publication it
could not read (once until a tick reads again), a document that names a
surface this build does not know, and whatever ended its observer. Anything
the module leaves unhandled in the session is recorded as `unhandled`.
Records go to `<AuditDirectory>/audit.toml`, `AuditDirectory` in
`powershell.toml`'s `[Xmip]` table, resolved from beside the module; unset,
the capability decides: `XMIP_AUDIT_DIRECTORY`, else the operating system's
log, which also takes a record the directory cannot.

## Reading the audit

`Get-XmipAudit` reads that file back, every program's records in it,
through the audit capability's one reader (`ProgramAudit.Read`, over
`xmip_audit_read_v1`; ADR-0062, amendment 2026-09-29), the reader `xmip
audit` and the web's Audit view call. It emits each `AuditEntry`, newest
first:

```powershell
Get-XmipAudit -Pattern <pattern> -Location <scope> -ComputerName <name>
    -Program <name> -AuditId <id> -Severity <word> -Action <word>
    -From <datetime> -To <datetime> -Sort <column> -Ascending
    -First <n> -Skip <n> -IncludeTotalCount -Verify
```

Each parameter is a word of the capability's query. `-Pattern` is `*` and
`?` over the location each record's process declared (a record with none is
at the root, which only `*` names); `-Location` a scope and everything
beneath it; `-ComputerName` the records of programs that declared no
location on that machine; `-AuditId` one record, which also binds from the
pipeline. `-From` and `-To` are `[datetime]`: a local time is converted to
Coordinated Universal Time (UTC), and a time with no kind, `[datetime]'2026-09-29'`, is read as UTC, as
`xmip audit --from 2026-09-29` reads it. Paging is PowerShell's own:
`-First` is the page (100 when omitted, 1000 at most), `-Skip` where it
starts, `-IncludeTotalCount` how many matched. Tab offers `-Severity`,
`-Sort` and `-Action` the capability's words. A query the capability does
not take ends with its REFUSED sentence (`XmipAuditQueryRefused`); with no
audit directory stated there is nothing to read, and it ends saying so
(`XmipAuditDirectoryUnstated`).

`-Verify` emits, instead of the records, one `AuditChain` for each writer of
the records matched — a node's location, or a program's name — its chain
walked whole: `Writer`, `Records`, `Whole`, and `Said`, OK or FAILED with
the first place it breaks, a record deleted, changed or out of order
(ADR-0070 clause 5). After them comes one `AuditFragment` for each part of
the file that is not a whole record — `Offset`, `Length`, `Sealed` and
`Said`: an interrupted write the next append sealed, said FAILED; or the
file's end, a write still going on, said UNFINISHED. It reads no payload,
so an Observer may run it (ADR-0009, amendment 2026-09-06).

## Every object has a table view

`Xmip.PowerShell.Format.ps1xml` ships beside the module and is named in the
manifest: a view for every type a cmdlet emits, a list view where one record
is opened (`XmipDeadMessageRecord`, `WorkProcessInstanceRecord`, `ReportProbed`,
`ReportFull`). A Message named by `Get-XmipDeadMessage -Message` or an
Instance by `Get-XmipInstance -Instance` is written under its type's name
with `#Opened` after it, so its list is what the console shows, as `xmip`
opens one, while a listing of the same type is a table. A
mood, an age and a figure are the words `English` in `Xmip.Surface` says,
the words `xmip` and the web views say; an outcome is OK or REFUSED;
`Format-List` still shows everything. A `ScopeItem`'s row wraps, so a node's
`Purpose` stands beneath its scope as `xmip list` writes it, and every cell
is shown whole rather than cut.

## Seeing it

In a fresh pwsh, from the estate root. The module talks to Xmip through the
runtime library, xmip-core-operate's, so that is built first:

```powershell
cargo build --manifest-path module/core/operation/operate/Cargo.toml
dotnet build module/core/operation/powershell/src/Xmip.PowerShell
Import-Module -Name posh-git
Import-Module -Name ./Xmip/Xmip.psd1
Import-Module -Name ./module/core/operation/powershell/src/Xmip.PowerShell/bin/Debug/net11.0/Xmip.PowerShell.psd1
Start-XmipTest -Suite Xmip.Test.System -Test RoundTrip `
    -Nodes RX1, WP1, TX1 `
    -NodeRole @{ RX1 = 'receiving'; WP1 = 'work-processing'; TX1 = 'sending' }
```

The node names are arguments, nothing more: `RX1`, `WP1` and `TX1` are how
the owner names nodes (ADR-0056, amendment 2026-11-12), and what each does
is the `-NodeRole` beside it; Xmip never reads the name. The cluster's name
is the Reference Environment's short name, and the shipped
`powershell.toml` follows that roll's snapshot. A few seconds after the roll
starts the prompt shows the segment, and it moves on every Enter;
`Stop-XmipTest` ends the roll. A node of your own, such as the one
`doc/getting-started.md` starts, is read by its local endpoint:
`Get-XmipHealth -Scope xmip:///<cluster> -Local xmip-<node>`.

Build before you import, never after, in the same session: a loaded module
locks its assemblies, and a build into them fails. For that reason the
import belongs in the session that wants the segment, not in a profile. A
console started with `-NoProfile` has skipped the profile that imports
posh-git, which the segment sits beside.

## Runtime and dependencies

Compiled by the .NET 11 SDK, targeting net11.0, which pwsh 7.7, the floor,
hosts (ADR-0014, amendment 2026-11-02). It compiles against
`Microsoft.PowerShell.SDK` and takes nothing of it into the output: pwsh
provides it.

It references `Xmip.Abi` from xmip-core-abi and `Xmip.Surface`, with the
Operate model beneath it, from xmip-core-operate, by project path inside the
composed estate (ADR-0052, amendment 2026-11-16), and nothing else. No Xmip
Rust crate is referenced, and none may be: that this project compiles
without a single Xmip source file is the proof the boundary works (ADR-0012
clause 2).

## Not this repository's

- Not the estate tooling. `Xmip/Xmip.psd1` lands commits and reconciles
  repositories; this operates a running Xmip, and their commands must not
  collide. Where the estate tooling reads a node's declared capability or a
  published snapshot, it builds this module and calls `Xmip.Surface`
  through it (ADR-0052, amendment 2026-09-24).
- Not a runtime, and holds no execution state.
- Not a competing prompt framework: it keeps and calls the prompt that was
  installed before it.
- Not a drive. A PowerShell provider over the scope tree was declined on
  2026-09-14 (ADR-0052): objects on the pipeline are the PowerShell shape
  here.

## Verification

`dotnet build`, then `Invoke-Pester -Path ./tests`. The build is the
estate's C# gate: the estate root's `Directory.Build.props` and
`.globalconfig`, which every .NET project builds with — the latest language,
every analyzer and style rule (`latest-all`; each rule turned off with its
reason), warnings as errors, code style enforced in the build, documentation
generated, packages restored from the lock file.

`tests/Xmip.PowerShell.Test.ps1` holds the PowerShell shape: the manifest
and the exports agree, every verb is approved, every object a cmdlet emits
has a table view, every act carries `-WhatIf` and no start, stop or restart
exists, the cmdlets read the surface the line names and follow it until
stopped, a failure and an act land as audit records, the configuration
document ships beside the module, and the prompt paints the color the
runtime names for a mood. The suite builds into a temporary directory and
imports from there, since a loaded binary module locks its own assembly and
testing out of `bin/` would block the next build. The rules beneath the
cmdlets — which surface wins, what a wildcard selects, what a status means,
how a rate is written, whether a module conforms — are tested once, in
`Xmip.Surface.Test` and `Xmip.Abi.Test`, and the runtime's own once in Rust,
where they are written.

The decisions that shape this are ADR-0014 (the operator surfaces), ADR-0027
(the operator boundary), ADR-0052 (one model every surface renders) and
ADR-0012 (the module boundary).

## Integration promotion

Use `Export-XmipIntegration` and `Import-XmipIntegration` to stage a candidate offline.
See `module/platform/configure/doc/integration-promotion.md` in the Xmip workspace for examples.
