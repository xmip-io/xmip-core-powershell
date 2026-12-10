#requires -PSEdition Core
#requires -Version 7.7.0

<#
.SYNOPSIS
    Writes the help Get-Help shows for every cmdlet of a binary module, as
    MAML, from the cmdlets' own doc comments.

.DESCRIPTION
    The build runs it after Xmip.PowerShell.dll is built (the CmdletHelp
    target in Xmip.PowerShell.csproj) and writes Xmip.PowerShell.dll-Help.xml
    beside the assembly, where PowerShell looks for a binary module's help.
    Until 2026-12-09 the module shipped none, and Get-Help showed every
    cmdlet's syntax and 'REMARKS None', though the C# said what each does.

    What PowerShell knows of a cmdlet comes from PowerShell: its name, its
    parameter sets, each parameter's type, position, whether it is mandatory,
    takes the pipeline or a wildcard, and what it writes, read from the
    assembly imported here. What a cmdlet and a parameter are for comes from
    the compiler's documentation file: a class's <para type="synopsis"> is
    the synopsis, its <remarks> the description and each <example> an
    example, its <code> the command and its paragraphs what it does; a
    property's <para type="description">, or its summary, the parameter's
    text. A cmdlet with no synopsis or no example, or a parameter with no
    text, is refused, so the build fails rather than ship a cmdlet without
    help.

    The parameters PowerShell adds itself are described here, once: -WhatIf
    and -Confirm where a cmdlet supports ShouldProcess, and -First, -Skip and
    -IncludeTotalCount where it supports paging. The common parameters are
    PowerShell's own help, about_CommonParameters.

.PARAMETER Assembly
    The binary module's assembly, built.

.PARAMETER Documentation
    The documentation file the compiler wrote for it.

.PARAMETER Destination
    The MAML file to write: the assembly's file name and -Help.xml, beside it.

.EXAMPLE
    $help = @{
        Assembly      = 'out/Xmip.PowerShell.dll'
        Documentation = 'out/Xmip.PowerShell.xml'
        Destination   = 'out/Xmip.PowerShell.dll-Help.xml'
    }
    ./build/New-CmdletHelp.ps1 @help
#>
using namespace System.Collections.Generic
using namespace System.Management.Automation
using namespace System.Xml

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Assembly,

    [Parameter(Mandatory)]
    [string] $Documentation,

    [Parameter(Mandatory)]
    [string] $Destination
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

[string] $script:Maml = 'http://schemas.microsoft.com/maml/2004/10'
[string] $script:Command = 'http://schemas.microsoft.com/maml/dev/command/2004/10'
[string] $script:Dev = 'http://schemas.microsoft.com/maml/dev/2004/10'

# What PowerShell adds to a cmdlet, said once for every cmdlet that has it.
[hashtable] $script:Added = @{
    WhatIf            = 'Says what the cmdlet would do, and does nothing.'
    Confirm           = 'Asks before the cmdlet acts.'
    First             = 'Writes at most this many.'
    Skip              = 'Skips this many before the first written.'
    IncludeTotalCount = 'Says how many there are in all before the first written.'
}

# A doc comment's paragraphs as plain text, one string each: <c> and <code>
# as their words, a <see cref> as the name it ends in, a <paramref> as its
# name, each <para> a paragraph of its own.
function ConvertTo-Paragraph {
    param([XmlNode] $Node)

    [System.Text.StringBuilder] $current = [System.Text.StringBuilder]::new()

    foreach ($child in @($Node.ChildNodes)) {
        if ($child.NodeType -ne [XmlNodeType]::Element) {
            # Text, and the white space between two elements, which is a space.
            if ($child -is [XmlCharacterData] -and
                $child -isnot [XmlComment]) {
                $null = $current.Append($child.Value)
            }
        }
        elseif ($child.LocalName -in 'para', 'list', 'item') {
            ConvertFrom-Said -Text $current.ToString()
            $null = $current.Clear()
            ConvertTo-Paragraph -Node $child
        }
        elseif ($child.LocalName -in 'see', 'seealso') {
            [string] $named = $child.GetAttribute('cref') -replace '^.*[.:]', ''
            $null = $current.Append(($child.InnerText ? $child.InnerText : $named))
        }
        elseif ($child.LocalName -in 'paramref', 'typeparamref') {
            $null = $current.Append($child.GetAttribute('name'))
        }
        else {
            $null = $current.Append($child.InnerText)
        }
    }

    ConvertFrom-Said -Text $current.ToString()
}

# Text as one paragraph, its white space one space; nothing where it is empty.
function ConvertFrom-Said {
    param([string] $Text)

    [string] $said = ($Text -replace '\s+', ' ').Trim()

    if ($said.Length -gt 0) {
        $said
    }
}

# A type's name in the documentation file: a nested type's with a dot.
function Get-DocumentationName {
    param([type] $Type)

    return $Type.FullName -replace '\+', '.'
}

function Write-Text {
    param([XmlWriter] $Writer, [string] $Prefix, [string] $Name, [string] $Text)

    [string] $space = switch ($Prefix) {
        'maml' { $script:Maml }
        'command' { $script:Command }
        default { $script:Dev }
    }
    $Writer.WriteElementString($Prefix, $Name, $space, $Text)
}

function Write-Description {
    param([XmlWriter] $Writer, [string[]] $Paragraph)

    $Writer.WriteStartElement('maml', 'description', $script:Maml)
    foreach ($said in $Paragraph) {
        Write-Text -Writer $Writer -Prefix 'maml' -Name 'para' -Text $said
    }
    $Writer.WriteEndElement()
}

# How a parameter takes the pipeline in any set it is in, in MAML's words.
function Get-PipelineInput {
    param([CommandParameterInfo[]] $Seen)

    [string[]] $how = @(
        if (@($Seen | Where-Object ValueFromPipeline).Count -gt 0) { 'ByValue' }
        if (@($Seen | Where-Object ValueFromPipelineByPropertyName).Count -gt 0) {
            'ByPropertyName'
        }
    )

    return $how.Count -gt 0 ? "True ($($how -join ', '))" : 'False'
}

function ConvertTo-Lower {
    param([bool] $Value)

    return $Value.ToString().ToLowerInvariant()
}

# One parameter: in a syntax line with no text, among the parameters with
# its text and its value's type even where it is a switch.
function Write-Parameter {
    param(
        [XmlWriter] $Writer,
        [CmdletInfo] $Cmdlet,
        [CommandParameterInfo[]] $Seen,
        [string[]] $Paragraph
    )

    $one = $Seen[0]
    [type] $type = [Nullable]::GetUnderlyingType($one.ParameterType) ?? $one.ParameterType
    [bool] $switch = $type -eq [SwitchParameter]
    $property = $Cmdlet.ImplementingType.GetProperty($one.Name)
    [bool] $globbing = $null -ne $property -and
    $property.IsDefined([SupportsWildcardsAttribute], $true)
    [int[]] $positions = @($Seen | Where-Object Position -GE 0 | ForEach-Object Position)
    [string[]] $aliases = @($one.Aliases)
    # Required where every set it is in requires it; each syntax line says
    # its own set.
    [bool] $mandatory = @($Seen | Where-Object { -not $_.IsMandatory }).Count -eq 0

    $Writer.WriteStartElement('command', 'parameter', $script:Command)
    $Writer.WriteAttributeString('required', (ConvertTo-Lower -Value $mandatory))
    $Writer.WriteAttributeString('variableLength', (ConvertTo-Lower -Value $type.IsArray))
    $Writer.WriteAttributeString('globbing', (ConvertTo-Lower -Value $globbing))
    $Writer.WriteAttributeString('pipelineInput', (Get-PipelineInput -Seen $Seen))
    $Writer.WriteAttributeString('position', $positions.Count -gt 0 ? "$($positions[0])" : 'named')
    $Writer.WriteAttributeString('aliases', $aliases.Count -gt 0 ? ($aliases -join ', ') : 'none')
    Write-Text -Writer $Writer -Prefix 'maml' -Name 'name' -Text $one.Name

    if ($Paragraph.Count -gt 0) {
        Write-Description -Writer $Writer -Paragraph $Paragraph
    }

    if (-not $switch -or $Paragraph.Count -gt 0) {
        $Writer.WriteStartElement('command', 'parameterValue', $script:Command)
        $Writer.WriteAttributeString('required', (ConvertTo-Lower -Value (-not $switch)))
        $Writer.WriteAttributeString('variableLength', (ConvertTo-Lower -Value $type.IsArray))
        $Writer.WriteString($type.Name)
        $Writer.WriteEndElement()
    }

    $Writer.WriteStartElement('dev', 'type', $script:Dev)
    Write-Text -Writer $Writer -Prefix 'maml' -Name 'name' -Text $type.FullName
    $Writer.WriteEndElement()
    $Writer.WriteEndElement()
}

# A parameter's text: its own doc comment, else what PowerShell adds.
function Get-ParameterText {
    param([CmdletInfo] $Cmdlet, [string] $Name)

    $property = $Cmdlet.ImplementingType.GetProperty($Name)

    if ($null -eq $property) {
        if (-not $script:Added.ContainsKey($Name)) {
            throw [System.InvalidOperationException]::new(
                "$($Cmdlet.Name) -$Name has no text: PowerShell adds it and nothing says it.")
        }
        return $script:Added[$Name]
    }

    [string] $documented = "P:$(Get-DocumentationName -Type $property.DeclaringType).$Name"
    $member = $script:Members[$documented]
    if ($null -eq ${member}?['summary']) {
        throw [System.IO.InvalidDataException]::new(
            "$($Cmdlet.Name) -$Name has no text: $documented has no summary.")
    }

    $described = $member['summary'].SelectSingleNode("para[@type='description']")
    ConvertTo-Paragraph -Node ($described ?? $member['summary'])
}

# The parameters a set shows: every one but the common parameters, the
# positional first in their order, then the mandatory, then the rest.
function Get-Shown {
    param([CommandParameterSetInfo] $Set)

    [ISet[string]] $common = [Cmdlet]::CommonParameters

    $Set.Parameters |
        Where-Object { -not $common.Contains($_.Name) } |
        Sort-Object -Stable -Property @(
            @{ Expression = { $_.Position -lt 0 } },
            @{ Expression = { $_.Position } },
            @{ Expression = { -not $_.IsMandatory } })
}

function Write-Example {
    param([XmlWriter] $Writer, [XmlNode] $Example, [int] $Number)

    # A command over several lines, each continued with a backtick, its
    # lines after the first indented as PowerShell's own help shows them.
    [string[]] $lines = @(
        $Example['code'].InnerText.Trim() -split "`n" | ForEach-Object Trim)
    [string] $code = $lines -join "`n    "
    [string] $title = "-------------------------- Example $Number --------------------------"

    $Writer.WriteStartElement('command', 'example', $script:Command)
    Write-Text -Writer $Writer -Prefix 'maml' -Name 'title' -Text $title
    Write-Text -Writer $Writer -Prefix 'dev' -Name 'code' -Text $code
    $Writer.WriteStartElement('dev', 'remarks', $script:Dev)
    foreach ($para in @($Example.SelectNodes('para'))) {
        foreach ($said in @(ConvertTo-Paragraph -Node $para)) {
            Write-Text -Writer $Writer -Prefix 'maml' -Name 'para' -Text $said
        }
    }
    $Writer.WriteEndElement()
    $Writer.WriteEndElement()
}

function Write-Cmdlet {
    param([XmlWriter] $Writer, [CmdletInfo] $Cmdlet)

    [string] $documented = "T:$(Get-DocumentationName -Type $Cmdlet.ImplementingType)"
    $member = $script:Members[$documented]
    $synopsis = ${member}?['summary']?.SelectSingleNode("para[@type='synopsis']")
    if ($null -eq $synopsis) {
        throw [System.IO.InvalidDataException]::new(
            "$($Cmdlet.Name) has no synopsis: $documented has no <para type=`"synopsis`">.")
    }
    [XmlNode[]] $examples = @($member.SelectNodes('example'))
    if ($examples.Count -eq 0) {
        throw [System.IO.InvalidDataException]::new(
            "$($Cmdlet.Name) has no example: $documented has no <example>.")
    }
    [string[]] $summary = @(ConvertTo-Paragraph -Node $synopsis)
    # The description: the summary's <para type="description">, then the
    # remarks.
    [string[]] $remarks = @(
        foreach ($described in @($member['summary'].SelectNodes("para[@type='description']"))) {
            ConvertTo-Paragraph -Node $described
        }
        if ($null -ne $member['remarks']) { ConvertTo-Paragraph -Node $member['remarks'] })

    $Writer.WriteStartElement('command', 'command', $script:Command)
    $Writer.WriteAttributeString('xmlns', 'maml', $null, $script:Maml)
    $Writer.WriteAttributeString('xmlns', 'dev', $null, $script:Dev)

    $Writer.WriteStartElement('command', 'details', $script:Command)
    Write-Text -Writer $Writer -Prefix 'command' -Name 'name' -Text $Cmdlet.Name
    Write-Description -Writer $Writer -Paragraph $summary
    Write-Text -Writer $Writer -Prefix 'command' -Name 'verb' -Text $Cmdlet.Verb
    Write-Text -Writer $Writer -Prefix 'command' -Name 'noun' -Text $Cmdlet.Noun
    $Writer.WriteEndElement()
    Write-Description -Writer $Writer -Paragraph ($remarks.Count -gt 0 ? $remarks : $summary)

    $Writer.WriteStartElement('command', 'syntax', $script:Command)
    foreach ($set in $Cmdlet.ParameterSets) {
        $Writer.WriteStartElement('command', 'syntaxItem', $script:Command)
        Write-Text -Writer $Writer -Prefix 'maml' -Name 'name' -Text $Cmdlet.Name
        foreach ($parameter in @(Get-Shown -Set $set)) {
            Write-Parameter -Writer $Writer -Cmdlet $Cmdlet -Seen @($parameter) -Paragraph @()
        }
        $Writer.WriteEndElement()
    }
    $Writer.WriteEndElement()

    $every = @($Cmdlet.ParameterSets | ForEach-Object { Get-Shown -Set $_ })
    # Each parameter's place in every set, grouped once and looked up by name.
    [hashtable] $byName = $every | Group-Object -Property Name -AsHashTable -AsString
    $Writer.WriteStartElement('command', 'parameters', $script:Command)
    foreach ($name in @($every | ForEach-Object Name | Select-Object -Unique)) {
        [string[]] $text = @(Get-ParameterText -Cmdlet $Cmdlet -Name $name)
        Write-Parameter -Writer $Writer -Cmdlet $Cmdlet -Seen @($byName[$name]) -Paragraph $text
    }
    $Writer.WriteEndElement()

    $Writer.WriteStartElement('command', 'returnValues', $script:Command)
    foreach ($written in @($Cmdlet.OutputType | ForEach-Object Name | Select-Object -Unique)) {
        $Writer.WriteStartElement('command', 'returnValue', $script:Command)
        $Writer.WriteStartElement('dev', 'type', $script:Dev)
        Write-Text -Writer $Writer -Prefix 'maml' -Name 'name' -Text $written
        $Writer.WriteEndElement()
        $Writer.WriteEndElement()
    }
    $Writer.WriteEndElement()

    $Writer.WriteStartElement('command', 'examples', $script:Command)
    for ([int] $at = 0; $at -lt $examples.Count; $at++) {
        Write-Example -Writer $Writer -Example $examples[$at] -Number ($at + 1)
    }
    $Writer.WriteEndElement()

    $Writer.WriteEndElement()
}

# Its white space kept: between <see cref="AbiBoundaries"/> and <c>xmip
# abi</c> it is the space between two words.
[XmlDocument] $read = [XmlDocument]::new()
$read.PreserveWhitespace = $true
$read.LoadXml([System.IO.File]::ReadAllText($Documentation))
[hashtable] $script:Members = @{}
foreach ($member in @($read.doc.members.member)) {
    $script:Members[$member.name] = $member
}

$module = Import-Module -Name $Assembly -PassThru -Force
$cmdlets = @($module.ExportedCmdlets.Values | Sort-Object -Property Name)

[XmlWriterSettings] $settings = [XmlWriterSettings]::new()
$settings.Indent = $true
$settings.Encoding = [System.Text.UTF8Encoding]::new($false)
[XmlWriter] $writer = [XmlWriter]::Create($Destination, $settings)

try {
    $writer.WriteStartDocument()
    $writer.WriteStartElement('helpItems', 'http://msh')
    $writer.WriteAttributeString('schema', 'maml')
    foreach ($cmdlet in $cmdlets) {
        Write-Cmdlet -Writer $writer -Cmdlet $cmdlet
    }
    $writer.WriteEndElement()
    $writer.WriteEndDocument()
}
finally {
    $writer.Dispose()
}

Write-Verbose -Message "Wrote the help of $($cmdlets.Count) cmdlets to $Destination."
