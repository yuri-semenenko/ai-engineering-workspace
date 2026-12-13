param(
    [string]$GeminiHome = $(if ($env:GEMINI_HOME) { $env:GEMINI_HOME } else { Join-Path $HOME '.gemini' })
)

$ErrorActionPreference = 'Stop'

function Install-File {
    param([string]$Source, [string]$Target)
    if (Test-Path -LiteralPath $Target) {
        $item = Get-Item -LiteralPath $Target -Force
        if ($item.PSIsContainer -or ($item.LinkType -in @('SymbolicLink', 'Junction'))) {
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
$ConfigDir = Split-Path -Parent $ScriptDir            # ...\gemini
$RepoRoot = Split-Path -Parent $ConfigDir
$PersonaWizard = Join-Path $RepoRoot 'scripts\create-persona.ps1'
$SourceContext = Join-Path $ConfigDir 'references\GEMINI.md'
$SourceCommands = Join-Path $ConfigDir 'commands'
$SourceSettings = Join-Path $ConfigDir 'settings.example.json'
$TargetContext = Join-Path $GeminiHome 'GEMINI.md'
$TargetCommands = Join-Path $GeminiHome 'commands'
$TargetSettings = Join-Path $GeminiHome 'settings.json'

if (-not (Test-Path -LiteralPath $SourceContext)) {
    throw "Source context not found: $SourceContext (run scripts\sync-codex-references.ps1 first)"
}
if (-not (Test-Path -LiteralPath $SourceCommands)) {
    throw "Source commands not found: $SourceCommands"
}
if (-not (Test-Path -LiteralPath $SourceSettings)) {
    throw "Source settings not found: $SourceSettings"
}

New-Item -ItemType Directory -Force -Path $GeminiHome | Out-Null

# Prefer the user's filled condensed persona over the committed template mirror.
$PersonaSource = Join-Path $RepoRoot 'persona\CLAUDE.md'
$PersonaFromWizard = Test-Path -LiteralPath $PersonaSource -PathType Leaf
if ((Test-Path -LiteralPath $TargetContext) -and -not (Test-Path -LiteralPath $TargetContext -PathType Leaf)) {
    throw "Persona target is not a regular file: $TargetContext"
}
if ($PersonaFromWizard) {
    Install-File $PersonaSource $TargetContext
} else {
    Install-File $SourceContext $TargetContext
}

# The committed mirror ships {{PLACEHOLDERS}}, and a half-edited CLAUDE.md ships
# them too. GEMINI.md is re-sent on every prompt, so either one costs tokens on
# every turn to say nothing. Count what actually landed rather than trusting
# which branch ran: a silent fallback used to end on a clean "installed" summary.
if (-not (Test-Path -LiteralPath $TargetContext -PathType Leaf)) {
    throw "Persona target is not a regular file: $TargetContext"
}
$PersonaUnfilled = @(Select-String -LiteralPath $TargetContext -Pattern '\{\{').Count

New-Item -ItemType Directory -Force -Path $TargetCommands | Out-Null
foreach ($entry in Get-ChildItem -LiteralPath $SourceCommands -Filter '*.toml' -File) {
    Install-File $entry.FullName (Join-Path $TargetCommands $entry.Name)
}

# Seed settings only on first install; never clobber a user's existing config.
if (Test-Path -LiteralPath $TargetSettings) {
    Write-Host "Left existing settings untouched: $TargetSettings"
    if ((Get-FileHash -LiteralPath $SourceSettings).Hash -ne (Get-FileHash -LiteralPath $TargetSettings).Hash) {
        Write-Host "Review settings: $TargetSettings differs from $SourceSettings. Compare tools and hooks before use."
        if (Select-String -LiteralPath $TargetSettings -Pattern "prettier --write|jq -r '[[(]?\.tool_input" -Quiet) {
            Write-Warning 'settings.json still has hooks from an earlier version that run Prettier on every write or pass when jq is missing. Merge the hooks from settings.example.json.'
        }
    }
} else {
    Install-File $SourceSettings $TargetSettings
    Write-Host "Seeded settings: $TargetSettings"
}

Write-Host "Gemini CLI context, commands, and settings installed."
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
Write-Host "Context target: $TargetContext (GEMINI.md, always-on persona)"
Write-Host "Commands target: $TargetCommands"
Write-Host "Settings target: $TargetSettings (tool allowlist + guardrail hooks + sandbox)"
Write-Host "Runtime state, auth, logs, sessions, telemetry, and cache files were not copied."

if (-not (Get-Command bash -ErrorAction SilentlyContinue)) {
    Write-Warning 'Guard scripts require Bash. Install Git for Windows.'
}
$jqReady = $false
if (Get-Command jq -ErrorAction SilentlyContinue) {
    try {
        $null = & jq -ne true
        $jqReady = ($LASTEXITCODE -eq 0)
    } catch { $jqReady = $false }
}
if (-not $jqReady) {
    Write-Warning 'jq is missing or unusable. The hooks will deny guarded operations until jq works.'
}
