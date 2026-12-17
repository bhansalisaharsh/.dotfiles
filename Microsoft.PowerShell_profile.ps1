# Start stopwatch
$sw = [System.Diagnostics.Stopwatch]::StartNew()

# --- Basic environment ---
$MaximumHistoryCount = 32767
$env:GIT_ASK_YESNO = 'false'

# --- Terminal capability detection ---
$script:IsDumbTerminal = $env:TERM -eq 'dumb'
$script:IsInteractiveHost = $Host.Name -match 'ConsoleHost|Visual Studio Code Host'
$script:HasVT = $false

try {
    if ($Host.UI -and $Host.UI.SupportsVirtualTerminal) {
        $script:HasVT = $true
    }
}
catch {
    $script:HasVT = $false
}

# In automation / agentic / dumb terminals, skip prompt customization entirely.
# This avoids starship, zoxide, PSReadLine, and ANSI/control-sequence issues.
if ($script:IsDumbTerminal -or -not $script:IsInteractiveHost) {
    $sw.Stop()
    return
}

# --- Helper predicates ---
function Test-CommandExists {
    param([Parameter(Mandatory)][string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Test-ModuleAvailable {
    param([Parameter(Mandatory)][string]$Name)
    return [bool](Get-Module -ListAvailable -Name $Name -ErrorAction SilentlyContinue)
}

# --- Lazy-load shims for deferred functions ---
function Invoke-When-Available {
    param(
        [string]$Name,
        [string]$Type = "Function",
        [Parameter(ValueFromRemainingArguments = $true)]
        [object[]]$Args
    )

    # Remove the shim before searching. Otherwise Get-Command finds the shim itself,
    # the loop never drains the queue, and the real command is never loaded.
    if ($Type -eq "Function") {
        Remove-Item "function:\$Name" -ErrorAction SilentlyContinue
    }
    elseif ($Type -eq "Alias") {
        Remove-Item "alias:\$Name" -ErrorAction SilentlyContinue
    }

    while (-not (Get-Command $Name -CommandType $Type -ErrorAction SilentlyContinue)) {
        if ($global:__initQueue -and $global:__initQueue.Count -gt 0) {
            & $global:__initQueue.Dequeue()
        }
        else {
            break
        }
    }

    if (Get-Command $Name -ErrorAction SilentlyContinue) {
        & $Name @Args
    }
    else {
        Write-Warning "'$Name' is not available."
    }
}

# Shim all deferred functions
foreach ($fn in @(
    'powerhelp', 'g', 'ga', 'gaa', 'gcsm', 'gca', 'grbi', 'gd', 'gst', 'gco', 'gb', 'gm',
    'glg', 'glgp', 'glgg', 'glog', 'grs', 'grst', 'gsta', 'gstaa', 'gf', 'gl', 'gp', 'uncommit',
    'pkill', 'less', 'tree', 'la', 'll', 'cat', 'tf' <# , 'k' #>
)) {
    Set-Item "function:\$fn" { param($args) Invoke-When-Available -Name $MyInvocation.MyCommand.Name -Args $args }
}

# --- 1. Immediate: prompt, navigation, predictor modules ---

# Starship prompt
if (Test-CommandExists 'starship') {
    try {
        if (-not (Test-Path function:\prompt -PathType Leaf -ErrorAction SilentlyContinue) -or
            ((Get-Content function:\prompt -ErrorAction Ignore) -notmatch 'starship')) {
            Invoke-Expression (& starship init powershell)
        }
    }
    catch {
        # Ignore prompt init failures in odd terminals
    }
}

# Zoxide init
$script:ZoxideLoaded = $false
if (Test-CommandExists 'zoxide') {
    try {
        Invoke-Expression (& { (zoxide init powershell | Out-String) })
        $script:ZoxideLoaded = [bool](Get-Command z -ErrorAction SilentlyContinue)
    }
    catch {
        $script:ZoxideLoaded = $false
    }
}

# Rebind cd and cdi only if zoxide actually loaded
if ($script:ZoxideLoaded) {
    if (Test-Path Function:\cd) { Remove-Item Function:\cd -Force -ErrorAction SilentlyContinue }
    if (Get-Alias cd -ErrorAction SilentlyContinue) { Remove-Item Alias:cd -Force -ErrorAction SilentlyContinue }
    Set-Alias cd z -Force

    if (Test-Path Function:\cdi) { Remove-Item Function:\cdi -Force -ErrorAction SilentlyContinue }
    if (Get-Alias cdi -ErrorAction SilentlyContinue) { Remove-Item Alias:cdi -Force -ErrorAction SilentlyContinue }

    if (Get-Command zi -ErrorAction SilentlyContinue) {
        Set-Alias cdi zi -Force
    }
}

# Load PowerType and CompletionPredictor if available
if ((Test-ModuleAvailable 'PowerType') -and -not (Get-Module PowerType)) {
    try {
        Import-Module PowerType -Global -ErrorAction Stop
        if (Get-Command Enable-PowerType -ErrorAction SilentlyContinue) {
            Enable-PowerType
        }
    }
    catch {}
}

if ((Test-ModuleAvailable 'CompletionPredictor') -and -not (Get-Module CompletionPredictor)) {
    try {
        Import-Module CompletionPredictor -Global -ErrorAction Stop
    }
    catch {}
}

# PSReadLine config only in VT-capable terminals
if ($script:HasVT -and (Test-ModuleAvailable 'PSReadLine')) {
    try {
        #Set-PSReadLineOption -EditMode Windows
        Set-PSReadLineOption -EditMode Emacs
        Set-PSReadLineOption -PredictionSource HistoryAndPlugin
        Set-PSReadLineOption -HistorySaveStyle SaveIncrementally
        Set-PSReadLineOption -PredictionViewStyle InlineView
        Set-PSReadLineOption -HistorySearchCursorMovesToEnd
        Set-PSReadLineOption -MaximumHistoryCount 32767
        Set-PSReadLineOption -Colors @{ Selection = "`e[7m" }
        Set-PSReadLineOption -WordDelimiters ';:,.[]{}()/\|^&*-=+''"–—― '

        #function Register-CarapaceCompletion {
        #    [CmdletBinding()]
        #    param (
        #        [Parameter(Mandatory, Position = 0)]
        #        [string[]] $AliasNames,
        #
        #        [Parameter(Mandatory, Position = 1)]
        #        [string]   $Executable
        #    )
        #
        #    if (-not $script:HasVT) { return }
        #    if (-not (Get-Variable _carapace_lazy -Scope Script -ErrorAction SilentlyContinue) -and
        #        -not (Get-Variable _carapace_lazy -Scope Global -ErrorAction SilentlyContinue)) {
        #        return
        #    }
        #
        #    $names = @($AliasNames) + $Executable
        #    Register-ArgumentCompleter -Native -CommandName $names -ScriptBlock $_carapace_lazy
        #}
    }
    catch {
        # Ignore PSReadLine config errors in constrained terminals
    }
}

# --- 2. Cleanup previous lazy loader ---
Get-EventSubscriber -SourceIdentifier PowerShell.OnIdle -ErrorAction SilentlyContinue |
    ForEach-Object { Unregister-Event -SourceIdentifier PowerShell.OnIdle -Force }

Remove-Variable -Name __initQueue -Scope Global -ErrorAction Ignore

# --- 3. Setup lazy-load task queue ---
$global:__initQueue = [System.Collections.Queue]::Synchronized([System.Collections.Queue]::new())

# Deferred: modules
$__initQueue.Enqueue({
    if (Test-ModuleAvailable 'PSFzf') {
        try { Import-Module -Name PSFzf -Global -ErrorAction Stop } catch {}
    }

    if (Test-ModuleAvailable 'PSReadLine') {
        try { Import-Module -Name PSReadLine -Global -ErrorAction Stop } catch {}
    }

    if (Test-ModuleAvailable 'Microsoft.WinGet.CommandNotFound') {
        try { Import-Module -Name Microsoft.WinGet.CommandNotFound -ErrorAction Stop } catch {}
    }
})

# Deferred: aliases, utils, help
$__initQueue.Enqueue({
    New-Module -ScriptBlock {
        function Test-LocalCommandExists {
            param([Parameter(Mandatory)][string]$Name)
            return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
        }

        # Git aliases
        if (Test-LocalCommandExists 'git') {
            # Set-Alias g git -Force

            function g { git @args }
            function ga { git add @args }
            function gaa { git add . }
            function gcsm { git commit --signoff --message "$args" }

            function gca {
                if ($args.Count -eq 0) { git commit --amend }
                elseif ($args.Count -eq 1) { git commit --amend $args }
                else { git commit --amend @args }
            }

            function grbi { git rebase --interactive @args }
            function gd { git diff @args }
            function gst { git status @args }
            function gco { git checkout @args }
            function gb { git branch @args }
            function gm { git merge @args }
            function glg { git log --show-notes="*" --stat @args }
            function glgp { git log --show-notes="*" --stat --patch @args }
            function glgg { git log --show-notes="*" --stat --graph @args }
            function glog { git log --oneline --show-notes="*" --graph @args }
            function grs { git restore @args }
            function grst { git restore --staged @args }
            function gsta { git stash }
            function gstaa { git stash apply }
            function gf { git fetch --verbose }

            function gl {
                if ($args.Count -eq 0) { git pull --verbose }
                elseif ($args.Count -eq 1) { git pull --verbose $args }
                else { git pull --verbose -- @args }
            }

            Remove-Item "Alias:gp" -Force -ErrorAction SilentlyContinue
            Remove-Item "Function:gp" -Force -ErrorAction SilentlyContinue
            Remove-Item "Cmdlet:gp" -Force -ErrorAction SilentlyContinue

            function gp {
                if ($args.Count -eq 0) { git push --verbose }
                elseif ($args.Count -eq 1) { git push --verbose $args }
                else { git push --verbose @args }
            }

            function uncommit { git reset --soft HEAD~1 }
        }

        # Utils
        function pkill {
            param([Parameter(Mandatory)][string]$Name)

            $procs = Get-Process -Name "*$Name*" -ErrorAction SilentlyContinue
            if (-not $procs) {
                Write-Warning "No matching process found."
                return
            }

            $procs | Stop-Process -Force
        }

        Remove-Item "Alias:less" -Force -ErrorAction SilentlyContinue
        function less { Get-Content @args | more }

        Remove-Item "Alias:tree" -Force -ErrorAction SilentlyContinue
        function tree {
            if (Test-LocalCommandExists 'eza') {
                eza --icons --tree @args
            }
            else {
                cmd /c tree
            }
        }

        if (Test-LocalCommandExists 'eza') {
            Set-Alias ls eza -Force
            function la { eza -lahg --color always --icons auto @args }
            function ll { eza -lahg --color always --icons auto @args }
        }
        else {
            function la { Get-ChildItem -Force @args }
            function ll { Get-ChildItem -Force @args }
        }

        if (Test-LocalCommandExists 'bat') {
            Set-Alias cat bat -Force
        }
        else {
            function cat { Get-Content @args }
        }

        Remove-Item "Alias:grep" -Force -ErrorAction SilentlyContinue
        Remove-Item "Function:grep" -Force -ErrorAction SilentlyContinue
        Remove-Item "Cmdlet:grep" -Force -ErrorAction SilentlyContinue

        if (Test-LocalCommandExists 'rg') {
            Set-Alias grep rg -Force
        }

        # Set-Alias k kubectl -Force

	function tf { terraform @args }
        # Set-Alias tf terraform -Force

        # Unified help command
        function powerhelp {
            param (
                [Parameter(Position = 0)]
                [string]$Topic
            )

            switch ($Topic) {
                "alias" {
                    Write-Host "`nAliases:`n" -ForegroundColor Cyan
                    Get-Alias | Sort-Object Name | Format-Table Name, Definition

                    Write-Host "`nCustom Functions:`n" -ForegroundColor Cyan
                    Get-Command -CommandType Function |
                        Where-Object {
                            $_.Name -in @(
                                'g', 'ga', 'gaa', 'gcsm', 'gca', 'grbi', 'gd', 'gst', 'gco', 'gb', 'gm',
                                'glg', 'glgp', 'glgg', 'glog', 'grs', 'grst', 'gsta', 'gstaa', 'gf', 'gl', 'gp',
                                'pkill', 'less', 'tree', 'la', 'll', 'cat', 'tf' <# , 'k' #>
                            )
                        } |
                        Sort-Object Name |
                        Select-Object Name, @{Label = "Definition"; Expression = { $_.Definition -replace '\s+', ' ' } } |
                        Format-Table -AutoSize
                }

                "keys" {
                    if (-not (Get-Command Get-PSReadLineKeyHandler -ErrorAction SilentlyContinue)) {
                        Write-Host "PSReadLine is not available in this terminal." -ForegroundColor Yellow
                        return
                    }

                    Write-Host "`nPowerShell Default Key Bindings:`n" -ForegroundColor Cyan

                    $defaultKeys = @(
                        'AcceptLine', 'BackwardChar', 'ForwardChar',
                        'BeginningOfLine', 'EndOfLine', 'ClearScreen',
                        'DeleteChar', 'BackwardDeleteChar',
                        'HistorySearchBackward', 'HistorySearchForward',
                        'YankLastArg', 'DeleteCharOrExit', 'BackwardKillWord'
                    )

                    Get-PSReadLineKeyHandler |
                        Where-Object { $_.Function -in $defaultKeys } |
                        Sort-Object Key |
                        ForEach-Object {
                            "{0,-15} -> {1,-30}" -f $_.Key, $_.Function
                        }

                    Write-Host "`nCustom Key Bindings:`n" -ForegroundColor Cyan

                    Get-PSReadLineKeyHandler |
                        Where-Object { $_.Function -notin $defaultKeys } |
                        Sort-Object Key |
                        ForEach-Object {
                            "{0,-15} -> {1,-30}" -f $_.Key, $_.Function
                        }
                }

                default {
                    Write-Host "Usage:" -ForegroundColor Yellow
                    Write-Host "  powerhelp alias   # Show aliases and custom functions"
                    Write-Host "  powerhelp keys    # Show keyboard shortcuts and movement keys"
                }
            }
        }
    } | Import-Module -Global
})

# Deferred: keybindings
$__initQueue.Enqueue({
    if (-not $script:HasVT) { return }
    if (-not (Get-Command Set-PSReadLineKeyHandler -ErrorAction SilentlyContinue)) { return }

    try {
	# Added functionality to Emacs edit mode
        #Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
        Set-PSReadLineKeyHandler -Chord "Ctrl+'" -Function ForwardChar
        Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
        Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
        Set-PSReadLineKeyHandler -Key Ctrl+LeftArrow -Function BackwardWord
        Set-PSReadLineKeyHandler -Key Ctrl+RightArrow -Function ForwardWord
        Set-PSReadLineKeyHandler -Key Ctrl+Delete -Function KillWord
        Set-PSReadLineKeyHandler -Key Ctrl+Backspace -Function BackwardKillWord
        Set-PSReadLineKeyHandler -Key Ctrl+w -Function BackwardKillWord

	## Already covered in Emacs edit mode
        #Set-PSReadLineKeyHandler -Key Ctrl+a -Function BeginningOfLine
        #Set-PSReadLineKeyHandler -Key Ctrl+e -Function EndOfLine
        #Set-PSReadLineKeyHandler -Key Ctrl+p -Function HistorySearchBackward
        #Set-PSReadLineKeyHandler -Key Ctrl+n -Function HistorySearchForward
        #Set-PSReadLineKeyHandler -Key Alt+f -Function ForwardWord
        #Set-PSReadLineKeyHandler -Key Alt+b -Function BackwardWord
        #Set-PSReadLineKeyHandler -Key Alt+d -Function DeleteWord
        #Set-PSReadLineKeyHandler -Key Ctrl+d -Function DeleteCharOrExit
        #Set-PSReadLineKeyHandler -Key Alt+w -Function CopyWord
        #Set-PSReadLineKeyHandler -Key Ctrl+u -Function BackwardDeleteLine
        #Set-PSReadLineKeyHandler -Key Ctrl+k -Function ForwardDeleteLine
        #Set-PSReadLineKeyHandler -Key Ctrl+y -Function Yank
        #Set-PSReadLineKeyHandler -Key Ctrl+h -Function BackwardDeleteChar
    }
    catch {}
})

# Deferred: ripgrep completions
$__initQueue.Enqueue({
    if (Test-CommandExists 'rg') {
        try {
            iex (& { (rg --generate=complete-powershell | Out-String) })
        }
        catch {}
    }
})

## Deferred: carapace completions
#$__initQueue.Enqueue({
#    if (-not (Test-CommandExists 'carapace')) { return }
#
#    try {
#        $env:CARAPACE_BRIDGES = 'zsh,fish,bash,inshellisense,powershell'
#        $env:CARAPACE_MATCH = '1'
#        carapace _carapace | Out-String | Invoke-Expression
#    }
#    catch {}
#})

# Final config tweaks
$__initQueue.Enqueue({
    if (Get-Command Set-PsFzfOption -ErrorAction SilentlyContinue) {
        try {
            Set-PsFzfOption -PSReadLineChordProvider 'Ctrl+f' -PSReadLineChordReverseHistory 'Ctrl+r'

	    ## Optional: Enable preview window during tab completion (toggle with Ctrl+/)
	    # Set-PsFzfOption -TabCompletionPreviewWindow 'hidden' # right|up|down|hidden

	    # Replace standard Tab completion with the fzf menu
            Set-PSReadLineKeyHandler -Key Tab -ScriptBlock { Invoke-FzfTabCompletion }
	    #Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
        }
        catch {}
    }
})

# --- 4. Idle event loader ---
Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -SupportEvent -Action {
    if ($global:__initQueue.Count -gt 0) {
        & $global:__initQueue.Dequeue()
    }
    else {
        Unregister-Event -SourceIdentifier PowerShell.OnIdle -Force
        Remove-Variable -Name __initQueue -Scope Global -Force -ErrorAction SilentlyContinue
    }
} | Out-Null

# --- 5. Print load time ---
$sw.Stop()
Write-Host "PowerShell prompt ready in $($sw.Elapsed.TotalSeconds) seconds`n"

# DO NOT MODIFY -- coreutils -- 60b36fc6-2d59-49df-be51-28dd2f4c3c9a
# vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv
# Inlining the template into the profile shaves off ~10ms (25%).
$script:__COREUTILS__ = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@('arch','b2sum','base32','base64','basename','basenc','cat','cksum','comm','cp','csplit','cut','date','df','dirname','du','echo','env','expr','factor','false','find','fmt','fold','grep','head','hostname','join','la','link','ln','ls','md5sum','mkdir','mktemp','mv','nl','nproc','numfmt','od','paste','pathchk','pr','printenv','printf','ptx','pwd','readlink','realpath','rm','rmdir','seq','sha1sum','sha224sum','sha256sum','sha384sum','sha512sum','shuf','sleep','sort','split','stat','sum','tac','tail','tee','test','touch','tr','true','truncate','tsort','unexpand','uniq','unlink','uptime','wc','xargs','yes'),
    [System.StringComparer]::OrdinalIgnoreCase
)

$script:__COREUTILS_FAST_SKIP__ = [regex]::new(
    '\b(?:' + ($script:__COREUTILS__ -join '|') + ')\b',
    [System.Text.RegularExpressions.RegexOptions]::Compiled -bor `
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

# Casting the scriptblock to Func<Ast,bool> once and reusing it avoids the
# per-FindAll scriptblock-to-delegate wrapping overhead (~1.7x faster).
$script:__COREUTILS_CMD_PREDICATE__ = [System.Func[System.Management.Automation.Language.Ast, bool]] {
    param($n) $n -is [System.Management.Automation.Language.CommandAst]
}

$script:__COREUTILS_ARG_SPECIAL__ = [char[]] @("'", '"', '`', '$')

# Wrap arguments into quotes. By being a function we can properly handle $variables.
# As per MSVCRT, any `\` before `"` must be doubled to escape them.
function global:__coreutils_q {
    param($s)
    '"' + (([string]$s) -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# PowerShell tokenizes `*"a"*` as [BareWord] instead of the expected [DoubleQuoted, BareWord, DoubleQuoted].
# To work around that we use... regex. Group 1 = 'single', 2 = "double", 3 = `escape, 4 = bare run.
$script:__COREUTILS_ARG_RX__ = [regex]::new(
    "'((?:[^']|'')*)'|""((?:[^""``]|""""|``.)*)""|``(.)|([^'""``]+)",
    [System.Text.RegularExpressions.RegexOptions]::Compiled
)
$script:__COREUTILS_ARG_EVAL__ = [System.Text.RegularExpressions.MatchEvaluator] {
    param($m)
    if ($m.Groups[1].Success) {
        # Single-quoted: literal. PS '' -> ', then MSVCRT-quote.
        $body = $m.Groups[1].Value.Replace("''", "'")
        if ($body -match '^(.*?)(\\+)$') {
            return '"' + ($matches[1] -replace '(\\*)"', '$1$1\"') + '"' + $matches[2]
        }
        return '"' + ($body -replace '(\\*)"', '$1$1\"') + '"'
    }
    if ($m.Groups[2].Success) {
        # Double-quoted: collapse PS quote-escapes to raw " / ', let ExpandString
        # resolve `n / `t / $var, then MSVCRT-quote.
        $body = $m.Groups[2].Value.
        Replace('`"', '"').
        Replace("``'", "'").
        Replace('""', '"')
        $body = $ExecutionContext.InvokeCommand.ExpandString($body)
        if ($body -match '^(.*?)(\\+)$') {
            return '"' + ($matches[1] -replace '(\\*)"', '$1$1\"') + '"' + $matches[2]
        }
        return '"' + ($body -replace '(\\*)"', '$1$1\"') + '"'
    }
    if ($m.Groups[3].Success) {
        # Backtick-escaped char outside a string: " -> \"; everything else
        # becomes a one-char quoted region so glob metas stay literal.
        $c = $m.Groups[3].Value
        if ($c -eq '"') {
            return '\"'
        }
        return '"' + $c + '"'
    }
    # Bare run: passed through unquoted so coreutils can glob it; expand $vars.
    return $ExecutionContext.InvokeCommand.ExpandString($m.Groups[4].Value)
}

# 0: not tested, 1: coreutils not installed, 2: coreutils installed.
$script:__COREUTILS_CMD_DIR_TEST__ = 0

# PSConsoleHostReadLine override that rewrites coreutils command names to their
# .cmd equivalents after PSReadLine returns (history keeps the original).
#
# Why .cmd over .exe: PSNativeCommandArgumentPassing = 'Windows' results in a behavior
# where passing bare quotes to CreateProcess() is impossible. This prevents us from
# passing "*" as "*" to coreutils and instead will be given as a bare *.
# This causes it to treat it as a glob pattern. "*.cmd" files however are automatically
# treated as PSNativeCommandArgumentPassing = 'Legacy', which preserves quotes.
# It is the only possible workaround and the only way coreutils can work at all.
function PSConsoleHostReadLine {
    [System.Diagnostics.DebuggerHidden()]
    param()

    $lastRunStatus = $?
    Microsoft.PowerShell.Core\Set-StrictMode -Off
    $line = [Microsoft.PowerShell.PSConsoleReadLine]::ReadLine($host.Runspace, $ExecutionContext, $lastRunStatus)

    # If the line contains no coreutils name, we don't need to parse the AST at all.
    if (-not $script:__COREUTILS_FAST_SKIP__.IsMatch($line)) {
        return $line
    }

    # Roamed/synced profiles can load this snippet on machines where coreutils is not installed.
    # Test for the existence of the command directory once and remember the result.
    if ($script:__COREUTILS_CMD_DIR_TEST__ -eq 0) {
        $script:__COREUTILS_CMD_DIR_TEST__ = 1
        if (Test-Path -LiteralPath 'C:\Program Files\coreutils\cmd\' -PathType Container -ErrorAction Ignore) {
            $script:__COREUTILS_CMD_DIR_TEST__ = 2
        }
    }
    if ($script:__COREUTILS_CMD_DIR_TEST__ -ne 2) {
        return $line
    }

    $ast = [System.Management.Automation.Language.Parser]::ParseInput($line, [ref]$null, [ref]$null)
    $commands = $ast.FindAll($script:__COREUTILS_CMD_PREDICATE__, $true)

    # Process right-to-left so earlier offsets stay valid after each splice.
    # In-place reverse beats Sort-Object for the typical 1-command line.
    if ($commands.Count -gt 1) {
        $commands = [System.Collections.Generic.List[object]]::new($commands)
        $commands.Reverse()
    }

    foreach ($cmd in $commands) {
        $name = $cmd.GetCommandName()
        if (!$name) {
            continue
        }

        $baseName = $name
        if ($name.EndsWith('.exe') -or $name.EndsWith('.cmd')) {
            $baseName = $name.Substring(0, $name.Length - 4)
        }
        if (!$script:__COREUTILS__.Contains($baseName)) {
            continue
        }

        # ls/la get colour + listing flags injected; la also rewrites to ls.
        $cmdElement = $cmd.CommandElements[0]
        $start = $cmdElement.Extent.StartOffset
        $end = $cmdElement.Extent.EndOffset
        $replacement = "& 'C:\Program Files\coreutils\cmd\"

        switch ($baseName) {
            'la' { $replacement += "ls.cmd' --color=auto -AFhl" }
            'ls' { $replacement += "ls.cmd' --color=auto" }
            default { $replacement += "$baseName.cmd'" }
        }

        # Walk command elements, merging adjacent ones whose extents touch
        # (e.g. `'a'*` parses as [SingleQuoted, BareWord] but is one shell word).
        # The inverse case `*'a'*` parses as a single BareWord whose text
        # contains the embedded quotes, which is why AST-only analysis
        # isn't enough and we still need to re-tokenize the source span.
        $argsStart = $end
        $argsEnd = $cmd.Extent.EndOffset
        $rewrittenArgs = ''
        $elements = $cmd.CommandElements
        $count = $elements.Count
        $i = 1
        while ($i -lt $count) {
            $first = $elements[$i]
            $wordStart = $first.Extent.StartOffset
            $wordEnd = $first.Extent.EndOffset
            $merged = $false
            while ($i + 1 -lt $count -and $elements[$i + 1].Extent.StartOffset -eq $wordEnd) {
                $i++
                $wordEnd = $elements[$i].Extent.EndOffset
                $merged = $true
            }
            $source = $line.Substring($wordStart, $wordEnd - $wordStart)
            $rewrittenArgs += $line.Substring($argsStart, $wordStart - $argsStart)
            $argsStart = $wordEnd
            # IndexOfAny beats running the regex per arg.
            if ($source.IndexOfAny($script:__COREUTILS_ARG_SPECIAL__) -lt 0) {
                $rewrittenArgs += $source
                $i++
                continue
            }
            # A single un-merged PS expression that needs $var resolution
            # (bare $var, "...$var...", $x.Member, $($expr), etc.).
            # Defer evaluation to runtime so the value reaches coreutils as a literal arg.
            # This matches POSIX behaviour where variable expansions don't result in globbing.
            if (-not $merged -and
                ($first -is [System.Management.Automation.Language.VariableExpressionAst] -or
                $first -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -or
                $first -is [System.Management.Automation.Language.MemberExpressionAst])) {
                $rewrittenArgs += '(__coreutils_q ' + $source + ')'
                $i++
                continue
            }
            # Slow path: re-tokenise and re-emit as MSVCRT-style quoting,
            # then wrap in PS single quotes so PS hands the body verbatim.
            $windowsQuoted = $script:__COREUTILS_ARG_RX__.Replace($source, $script:__COREUTILS_ARG_EVAL__)
            $rewrittenArgs += "'" + $windowsQuoted.Replace("'", "''") + "'"
            $i++
        }
        $rewrittenArgs += $line.Substring($argsStart, $argsEnd - $argsStart)

        $line = $line.Substring(0, $start) + $replacement + $rewrittenArgs + $line.Substring($argsEnd)
    }

    return $line
}
# ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
# DO NOT MODIFY -- coreutils -- 60b36fc6-2d59-49df-be51-28dd2f4c3c9a
