param(
    [ValidateSet('Copy', 'Symlink')]
    [string]$Mode = 'Copy'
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
$ConfigDir = Split-Path -Parent $ScriptDir            # ...\claude-code
$RepoRoot = Split-Path -Parent $ConfigDir
$PersonaDir = Join-Path $RepoRoot 'persona'
$SourceClaude = Join-Path $ConfigDir '.claude'
$TargetClaude = Join-Path $HOME '.claude'

function Test-IsLink {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    $item = Get-Item -LiteralPath $Path -Force
    return [bool]($item.LinkType -in @('SymbolicLink', 'Junction'))
}

if ($Mode -eq 'Copy' -and (Test-IsLink $TargetClaude)) {
    throw 'Existing link. Follow the migration steps in claude-code/README.md.'
}
if ($Mode -eq 'Symlink' -and (Test-Path -LiteralPath $TargetClaude)) {
    throw 'Symlink mode requires an unused target. Existing profile left in place.'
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

# Copy only package assets. Existing settings and runtime state stay in place.
if ($Mode -eq 'Symlink') {
    Write-Warning 'Development link. Changes in this checkout affect the active profile.'
    try {
        New-Item -ItemType SymbolicLink -Path $TargetClaude -Target $SourceClaude | Out-Null
    } catch {
        throw 'Could not create symlink. Enable Developer Mode or use Copy mode.'
    }
} else {
    New-Item -ItemType Directory -Force -Path $TargetClaude | Out-Null
    foreach ($name in 'statusline.sh', 'settings.example.json') {
        Install-File (Join-Path $SourceClaude $name) (Join-Path $TargetClaude $name)
    }
    foreach ($name in 'agents', 'hooks', 'memory-seed.example', 'skills') {
        $src = Join-Path $SourceClaude $name
        $dst = Join-Path $TargetClaude $name
        if ((Test-IsLink $src) -or (Test-IsLink $dst)) { throw "Refusing linked directory: $name" }
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        $dirs = if ($name -eq 'skills') {
            Get-ChildItem -LiteralPath $src -Directory | Where-Object { $_.Name -ne 'synced' }
        } else { Get-Item -LiteralPath $src }
        $pattern = if ($name -eq 'hooks') { '*.sh' } else { '*.md' }
        foreach ($dir in $dirs) {
            $dest = if ($name -eq 'skills') { Join-Path $dst $dir.Name } else { $dst }
            if ((Test-IsLink $dir.FullName) -or (Test-IsLink $dest)) { throw "Refusing linked directory: $dest" }
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            foreach ($file in Get-ChildItem -LiteralPath $dir.FullName -File -Filter $pattern) {
                if (Test-IsLink $file.FullName) { throw "Refusing linked asset: $file" }
                Install-File $file.FullName (Join-Path $dest $file.Name)
            }
        }
    }
}

Install-File (Join-Path $PersonaDir 'CLAUDE.md') (Join-Path $TargetClaude 'CLAUDE.md')
$personaFull = Join-Path $PersonaDir 'persona.md'
if (Test-Path -LiteralPath $personaFull) {
    Install-File $personaFull (Join-Path $HOME 'persona.md')
}
$settings = Join-Path $TargetClaude 'settings.json'
if (-not (Test-Path -LiteralPath $settings)) {
    Install-File (Join-Path $SourceClaude 'settings.example.json') $settings
    Write-Host 'Seeded settings.json from settings.example.json.'
} elseif ((Get-FileHash -LiteralPath (Join-Path $SourceClaude 'settings.example.json')).Hash -ne (Get-FileHash -LiteralPath $settings).Hash) {
    Write-Host "Review settings: $settings differs from $(Join-Path $TargetClaude 'settings.example.json'). Compare permissions and hooks before use."
    if (Select-String -LiteralPath $settings -Pattern "prettier --write|jq -r '[[(]?\.tool_input" -Quiet) {
        Write-Warning 'settings.json still has hooks from an earlier version that run Prettier on every write or pass when jq is missing. Merge the hooks from settings.example.json.'
    }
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
