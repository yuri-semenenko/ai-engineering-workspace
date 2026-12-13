param(
    [ValidateSet('Copy', 'Symlink')]
    [string]$Mode = 'Copy'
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
$ConfigDir = Split-Path -Parent $ScriptDir            # ...\claude-code
$RepoRoot = Split-Path -Parent $ConfigDir
$PersonaDir = Join-Path $RepoRoot 'persona'
$SourceClaude = Join-Path $ConfigDir '.claude'
$TargetClaude = Join-Path $HOME '.claude'

function Test-IsReparsePoint {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    $item = Get-Item -LiteralPath $Path -Force
    return [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

function Backup-ExistingPath {
    param([string]$Path)

    if (Test-Path -LiteralPath $Path) {
        # Random tail: the timestamp alone collides when the installer runs
        # twice in the same second, and Move-Item onto an existing backup is a
        # hard error.
        $stamp = '{0}-{1:D4}' -f (Get-Date -Format 'yyyyMMddHHmmss'), (Get-Random -Maximum 10000)
        $backup = "$Path.backup.$stamp"
        Move-Item -LiteralPath $Path -Destination $backup
        Write-Host "Moved existing path to $backup"
    }
}

if (-not (Test-Path -LiteralPath $SourceClaude)) {
    throw "Source Claude config not found: $SourceClaude"
}

New-Item -ItemType Directory -Force -Path $HOME | Out-Null

# --- 1. Persona: generate the user's own files on first install ---------------
if (-not (Test-Path -LiteralPath (Join-Path $PersonaDir 'CLAUDE.md'))) {
    Write-Host 'No persona found yet. Running the persona wizard...'
    & powershell -NoProfile -File (Join-Path $RepoRoot 'scripts\create-persona.ps1')
}

# --- 2. Provision user-specific files into the source tree (gitignored) -------
Copy-Item -LiteralPath (Join-Path $PersonaDir 'CLAUDE.md') -Destination (Join-Path $SourceClaude 'CLAUDE.md') -Force
$personaFull = Join-Path $PersonaDir 'persona.md'
if (Test-Path -LiteralPath $personaFull) {
    Install-File $personaFull (Join-Path $HOME 'persona.md')
}
$settings = Join-Path $SourceClaude 'settings.json'
if (-not (Test-Path -LiteralPath $settings)) {
    Copy-Item -LiteralPath (Join-Path $SourceClaude 'settings.example.json') -Destination $settings -Force
    Write-Host 'Seeded settings.json from settings.example.json (edit freely; it is gitignored).'
}

# --- 3. Symlink or copy the .claude tree --------------------------------------
if ($Mode -eq 'Symlink') {
    if (Test-Path -LiteralPath $TargetClaude) {
        if (Test-IsReparsePoint -Path $TargetClaude) {
            Remove-Item -LiteralPath $TargetClaude -Force
        } else {
            Backup-ExistingPath -Path $TargetClaude
        }
    }

    try {
        New-Item -ItemType SymbolicLink -Path $TargetClaude -Target $SourceClaude | Out-Null
    } catch {
        throw "Could not create symlink. Re-run as Administrator, enable Developer Mode, or use the default Copy mode."
    }
} else {
    Backup-ExistingPath -Path $TargetClaude
    Copy-Item -Path $SourceClaude -Destination $TargetClaude -Recurse -Force
}

Write-Host "Claude config installed in $Mode mode."
Write-Host "Claude config target: $TargetClaude"
Write-Host "Codex references are provisioned separately by codex\scripts\install.windows.ps1."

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
    Write-Warning 'jq is missing or unusable. The hooks will ask for confirmation until jq works.'
}
