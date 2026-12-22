#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Install my Chocolatey packages on a Windows 11 laptop.

.DESCRIPTION
    Skips packages that are already installed, so re-runs are fast. Only packages that
    aren't installed yet are checked against the Chocolatey repository. Installs everything
    that's missing in a single choco call.

.PARAMETER Upgrade
    Also upgrade packages that are already installed.

.PARAMETER DryRun
    Show what would be installed or upgraded without changing anything.

.EXAMPLE
    .\install_via_choco.ps1            # install anything missing
    .\install_via_choco.ps1 -DryRun    # preview
    .\install_via_choco.ps1 -Upgrade   # install missing + upgrade the rest
#>
[CmdletBinding()]
param(
    [switch]$Upgrade,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# Top-level packages only. Dependencies (*.install, *.portable variants pulled in by
# their parents, KB*, vcredist*, dotnetfx, chocolatey-* extensions) install automatically.
$groups = [ordered]@{
    'Shell & terminal'        = @('starship', 'zellij', 'nerd-fonts-JetBrainsMono', 'zoxide', 'fzf', 'eza', 'bat', 'tealdeer', 'less')
    'Search & files'          = @('fd', 'ripgrep', 'ripgrep-all', '7zip', 'jq')
    'Editors & LSPs'          = @('neovim', 'helix', 'tree-sitter', 'typos-lsp', 'terraform-lsp')
    'Git & GitHub'            = @('gh', 'github-copilot-cli', 'lazygit', 'jujutsu.portable')
    'Containers & registries' = @('docker-cli', 'docker-compose', 'docker-buildx-cli', 'podman-machine', 'lazydocker', 'jfrog-cli', 'wsl2', 'wsl-ubuntu-2204')
    'Languages & toolchains'  = @('uv', 'ruff', 'pyrefly', 'mise', 'nvm', 'zig', 'winlibs', 'make')
    'GNU / Unix utilities'    = @('mscoreutils', 'sed', 'gawk', 'diffutils', 'patch', 'which', 'gzip', 'unzip')
    'Documents & media'       = @('pandoc', 'poppler', 'ffmpeg')
    'Desktop apps'            = @('powertoys', 'autohotkey', 'translucenttb')
}

if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
    Write-Host 'Chocolatey is not installed. See https://chocolatey.org/install' -ForegroundColor Red
    exit 1
}

# choco 2.x: `choco list` is local-only; --limit-output gives "name|version" lines.
$installed = @{}
foreach ($line in (choco list --limit-output)) {
    $name, $version = $line -split '\|', 2
    if ($name) { $installed[$name.ToLower()] = $version }
}

$toInstall = [System.Collections.Generic.List[string]]::new()
$toUpgrade = [System.Collections.Generic.List[string]]::new()
$missing   = [System.Collections.Generic.List[string]]::new()

foreach ($group in $groups.Keys) {
    Write-Host "`n=== $group ===" -ForegroundColor Cyan
    foreach ($pkg in $groups[$group]) {
        $key = $pkg.ToLower()
        if ($installed.ContainsKey($key)) {
            Write-Host ("[INSTALLED] {0} {1}" -f $pkg, $installed[$key]) -ForegroundColor DarkGray
            $toUpgrade.Add($pkg)
            continue
        }
        $result = choco search $pkg --exact --limit-output
        if ($result) {
            Write-Host "[TO INSTALL] $result" -ForegroundColor Green
            $toInstall.Add($pkg)
        } else {
            Write-Host "[MISSING]   $pkg (not in the Chocolatey repository; check the ID)" -ForegroundColor Red
            $missing.Add($pkg)
        }
    }
}

# 0 = success; 1641 / 3010 = success, reboot required
$okCodes = @(0, 1641, 3010)
$failed = $false

function Invoke-Choco([string]$verb, [System.Collections.Generic.List[string]]$list) {
    if ($list.Count -eq 0) { return }
    Write-Host "`n=== choco $verb ($($list.Count)) ===" -ForegroundColor Cyan
    if ($DryRun) {
        Write-Host "[DRY RUN] choco $verb $($list -join ' ') -y --no-progress" -ForegroundColor Yellow
        return
    }
    choco $verb $list.ToArray() -y --no-progress
    if ($LASTEXITCODE -notin $okCodes) {
        Write-Host "choco $verb finished with exit code $LASTEXITCODE" -ForegroundColor Red
        $script:failed = $true
    } elseif ($LASTEXITCODE -ne 0) {
        Write-Host 'A reboot is required to finish some installs.' -ForegroundColor Yellow
    }
}

Invoke-Choco 'install' $toInstall
if ($Upgrade) { Invoke-Choco 'upgrade' $toUpgrade }

Write-Host "`n=== Summary ===" -ForegroundColor Cyan
Write-Host ("Already installed: {0}" -f ($toUpgrade.Count))
Write-Host ("Installed now:     {0}" -f ($(if ($DryRun) { 0 } else { $toInstall.Count })))
if ($missing.Count) { Write-Host ("Not found:         {0}" -f ($missing -join ', ')) -ForegroundColor Red }
if (-not $DryRun -and $toInstall.Count) {
    Write-Host 'Open a new terminal so PATH changes take effect.' -ForegroundColor Yellow
}

if ($failed) { exit 1 }