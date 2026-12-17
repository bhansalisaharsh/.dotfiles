# Run as Administrator

$packages = @(
    "gh"
    "zellij"
    "fzf"
    "zoxide"
    "ripgrep-all"
    "jujutsu.portable"
    "mscoreutils"
    "7zip"
    "starship"
    "autohotkey"
    "fd"
    "lazygit"
    "tealdeer"
    "Bat"
    "powertoys"
    "nerd-fonts-JetBrainsMono"
    "nvim"
    "uv"
    "translucenttb"
    "wsl2"
    "eza"
    "gnuwin32-coreutils"
    "sed"
    "gawk"
    "diffutils"
    "patch"
    "which"
    "gzip"
    "unzip"
    "make"
    "jq"
)

$validPackages = @()

Write-Host "=== Running Chocolatey Search Check ===" -ForegroundColor Cyan

foreach ($pkg in $packages) {
    # --exact ensures we check the exact package ID; --limit-output gives clean 'name|version' lines
    $result = choco search $pkg --exact --limit-output
    if ($result) {
        Write-Host "[FOUND]   $result" -ForegroundColor Green
        $validPackages += $pkg
    } else {
        Write-Host "[MISSING] $pkg (not found in Choco repository)" -ForegroundColor Red
    }
}

Write-Host "`n=== Installing Valid Packages ===" -ForegroundColor Cyan

if ($validPackages.Count -gt 0) {
    choco install $validPackages -y
} else {
    Write-Host "No valid packages found to install." -ForegroundColor Yellow
}

