# Symlink the canonical AGENTS.md into each AI coding tool's global config location.
# Requires Administrator or Windows Developer Mode (needed to create symlinks).
# Idempotent: safe to re-run. Existing regular files are backed up to <name>.bak.

$source = Join-Path $HOME ".config\.dotfiles\code-skills\AGENTS.md"

$targets = @(
  (Join-Path $HOME ".claude\AGENTS.md"),                   # Claude Code (imported by ~/.claude/CLAUDE.md)
  (Join-Path $HOME ".codex\AGENTS.md"),                    # OpenAI Codex
  (Join-Path $HOME ".copilot\copilot-instructions.md")     # GitHub Copilot CLI
)

if (-not (Test-Path $source))
{
  Write-Error "Source not found: $source"
  exit 1
}

foreach ($target in $targets)
{
  $item = Get-Item $target -Force -ErrorAction SilentlyContinue

  if ($item -and $item.LinkType -eq "SymbolicLink" -and $item.Target -eq $source)
  {
    Write-Host "Already linked: $target"
    continue
  }

  New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null

  if ($item)
  {
    Move-Item -Path $target -Destination "$target.bak" -Force
    Write-Host "Backed up existing file: $target.bak"
  }

  New-Item -ItemType SymbolicLink -Path $target -Target $source | Out-Null
  Write-Host "Linked: $target -> $source"
}
