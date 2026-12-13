param(
    [string]$CodexHome = $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' })
)

$ErrorActionPreference = 'Stop'

function Install-File {
    param([string]$Source, [string]$Target)
    if (Test-Path -LiteralPath $Target) {
        $item = Get-Item -LiteralPath $Target -Force
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Target is not a regular file: $Target"
        }
        if ((Get-FileHash -LiteralPath $Source).Hash -eq (Get-FileHash -LiteralPath $Target).Hash) { return }
        $backup = "$($item.FullName).pre-assistant-config.$([guid]::NewGuid().ToString('N'))"
        [IO.File]::Copy($item.FullName, $backup, $false)
        Write-Host "Backed up $Target to $backup"
    }
    Copy-Item -LiteralPath $Source -Destination $Target -Force
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigDir = Split-Path -Parent $ScriptDir            # ...\codex
$RepoRoot = Split-Path -Parent $ConfigDir
$PersonaWizard = Join-Path $RepoRoot 'scripts\create-persona.ps1'
$SourceReferences = Join-Path $ConfigDir 'references'
$SourceSkills = Join-Path $ConfigDir 'skills'
$SourceAgents = Join-Path $ConfigDir 'AGENTS.md'
$TargetReferences = Join-Path $CodexHome 'references'
$TargetSkills = Join-Path $CodexHome 'skills'
$TargetAgents = Join-Path $CodexHome 'AGENTS.md'

if (-not (Test-Path -LiteralPath $SourceReferences)) {
    throw "Source references not found: $SourceReferences"
}
if (-not (Test-Path -LiteralPath $SourceSkills)) {
    throw "Source skills not found: $SourceSkills"
}
if (-not (Test-Path -LiteralPath $SourceAgents)) {
    throw "Source AGENTS.md not found: $SourceAgents"
}

function Install-Tree {
    param([string]$Source, [string]$Target)
    if ((Test-Path -LiteralPath $Target) -and ((Get-Item -LiteralPath $Target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Refusing linked directory: $Target"
    }
    New-Item -ItemType Directory -Force -Path $Target | Out-Null
    foreach ($entry in Get-ChildItem -LiteralPath $Source) {
        $dst = Join-Path $Target $entry.Name
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refusing linked source: $entry" }
        if ($entry.PSIsContainer) {
            Install-Tree $entry.FullName $dst
        } elseif ($entry.FullName -ne (Join-Path $SourceReferences 'persona.md')) {
            Install-File $entry.FullName $dst
        }
    }
}

Install-Tree $SourceReferences $TargetReferences

# Prefer the user's filled persona (scripts\create-persona.ps1) over the
# committed template mirror. Falls back to the mirror when codex\ is standalone.
$PersonaSource = Join-Path $RepoRoot 'persona\persona.md'
$PersonaFromWizard = Test-Path -LiteralPath $PersonaSource -PathType Leaf
if ($PersonaFromWizard) {
    Install-File $PersonaSource (Join-Path $TargetReferences 'persona.md')
} else {
    Install-File (Join-Path $SourceReferences 'persona.md') (Join-Path $TargetReferences 'persona.md')
}

# The committed mirror ships {{PLACEHOLDERS}}, and a half-edited persona.md
# ships them too. Codex loads whichever landed and reads them as literal text,
# so count what is actually in the installed file rather than trusting which
# branch ran: a silent fallback used to end on a clean "installed" summary.
$PersonaTarget = Join-Path $TargetReferences 'persona.md'
if (-not (Test-Path -LiteralPath $PersonaTarget -PathType Leaf)) {
    throw "Persona target is not a regular file: $PersonaTarget"
}
$PersonaUnfilled = @(Select-String -LiteralPath $PersonaTarget -Pattern '\{\{').Count

Install-Tree $SourceSkills $TargetSkills

New-Item -ItemType Directory -Force -Path $CodexHome | Out-Null
Install-File $SourceAgents $TargetAgents

Write-Host "Codex references, user skills, and AGENTS.md installed."
if ($PersonaUnfilled -gt 0) {
    if ($PersonaFromWizard) {
        Write-Host "Persona: INCOMPLETE. $PersonaSource still holds $PersonaUnfilled unfilled {{PLACEHOLDER}} line(s), copied as-is."
    } else {
        Write-Host "Persona: TEMPLATE ONLY. No $PersonaSource, so the committed mirror landed with $PersonaUnfilled unfilled {{PLACEHOLDER}} line(s)."
    }
    if ($PersonaFromWizard) {
        Write-Host "Finish filling $PersonaSource, then re-run this installer."
    } elseif (Test-Path -LiteralPath $PersonaWizard -PathType Leaf) {
        Write-Host ('Run: pwsh -NoProfile -File "{0}". Then re-run this installer.' -f $PersonaWizard)
    } else {
        Write-Host 'This standalone package has no persona wizard. Run the wizard and installer from a full repository checkout.'
    }
} elseif ($PersonaFromWizard) {
    Write-Host "Persona: installed from $PersonaSource."
} else {
    Write-Host "Persona: installed from the committed mirror; no $PersonaSource, and nothing was left to fill."
}
Write-Host "References target: $TargetReferences"
Write-Host "Skills target: $TargetSkills"
Write-Host "AGENTS.md target: $TargetAgents (always-on git guardrails)"
Write-Host "Runtime state, auth, logs, sessions, telemetry, and cache files were not copied."
