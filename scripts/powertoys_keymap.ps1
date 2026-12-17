<#
.SYNOPSIS
    Sync PowerToys Keyboard Manager remaps between this repo and the local PowerToys install.

.DESCRIPTION
    -Import  copies powertoys/keyboard-manager/default.json from the repo into PowerToys,
             makes it the active Keyboard Manager profile, and restarts PowerToys so it loads.
    -Export  copies the live PowerToys config back into the repo (run after editing remaps
             in the Keyboard Manager editor, then commit the change).

    Copies rather than symlinks, because PowerToys may replace the file when it saves,
    which would silently break a link.

.EXAMPLE
    ./scripts/powertoys_keymap.ps1 -Import
.EXAMPLE
    ./scripts/powertoys_keymap.ps1 -Export
#>
[CmdletBinding(DefaultParameterSetName = 'Import')]
param(
    [Parameter(ParameterSetName = 'Import')][switch]$Import,
    [Parameter(ParameterSetName = 'Export', Mandatory)][switch]$Export,
    [Parameter(ParameterSetName = 'Import')][switch]$NoRestart
)

$ErrorActionPreference = 'Stop'

$repoFile  = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\powertoys\keyboard-manager\default.json'))
$kbmDir    = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerToys\Keyboard Manager'
$liveFile  = Join-Path $kbmDir 'default.json'
$kbmConfig = Join-Path $kbmDir 'settings.json'

if ($Export) {
    if (-not (Test-Path $liveFile)) { throw "No live Keyboard Manager config at $liveFile" }
    New-Item -ItemType Directory -Force (Split-Path $repoFile) | Out-Null
    Copy-Item $liveFile $repoFile -Force
    Write-Host "Exported $liveFile -> $repoFile"
    return
}

# --- Import ---
if (-not (Test-Path $repoFile)) { throw "Repo config not found: $repoFile" }
Get-Content $repoFile -Raw | ConvertFrom-Json | Out-Null   # fail early on invalid JSON

New-Item -ItemType Directory -Force $kbmDir | Out-Null
if (Test-Path $liveFile) {
    $backup = "$liveFile.bak"
    Copy-Item $liveFile $backup -Force
    Write-Host "Backed up existing config -> $backup"
}
Copy-Item $repoFile $liveFile -Force
Write-Host "Imported $repoFile -> $liveFile"

# Make sure 'default' is the active profile
if (Test-Path $kbmConfig) {
    $cfg = Get-Content $kbmConfig -Raw | ConvertFrom-Json
    if ($cfg.properties.activeConfiguration.value -ne 'default') {
        $cfg.properties.activeConfiguration.value = 'default'
        $cfg | ConvertTo-Json -Depth 10 -Compress | Set-Content $kbmConfig -Encoding utf8NoBOM
        Write-Host "Set active Keyboard Manager profile to 'default'"
    }
}

if ($NoRestart) { Write-Host 'Skipped PowerToys restart; restart it to load the new remaps.'; return }

$exe = @(
    (Join-Path $env:ProgramFiles 'PowerToys\PowerToys.exe'),
    (Join-Path $env:LOCALAPPDATA 'PowerToys\PowerToys.exe')
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $exe) { Write-Warning 'PowerToys not found; install it, then re-run -Import.'; return }

Get-Process -Name 'PowerToys*' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 2
Start-Process $exe
Write-Host 'Restarted PowerToys.'
