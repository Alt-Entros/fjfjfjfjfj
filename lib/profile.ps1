# Ryoku for Windows - the "# >>> ryoku >>>" block in the PowerShell profiles (dot-sourced by install.ps1; RyokuSettings.exe calls Set-RyokuProfile through it).
#
# Only in an interactive shell. Tools like nvim run "powershell -NonInteractive -Command ..." and read its
# output - a fastfetch greeting there would be glued to every result (nvim's checkhealth saw "ALT@Native"
# as the version of git, fd, ...).

function Get-RyokuProfilePaths {
    $docs = [Environment]::GetFolderPath('MyDocuments')
    return @(
        (Join-Path $docs 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $docs 'PowerShell\Microsoft.PowerShell_profile.ps1')
    )
}

# $true when the profiles currently run fastfetch
function Test-RyokuGreeting {
    foreach ($pf in Get-RyokuProfilePaths) {
        if ((Test-Path -LiteralPath $pf) -and (Select-String -LiteralPath $pf -Pattern '\{ fastfetch \}' -Quiet)) { return $true }
    }
    return $false
}

# writes (or refreshes) the block in both profiles; returns the files it wrote
function Set-RyokuProfile([bool]$Greeting = $true) {
    $line = if ($Greeting) {
        'if ($ryokuInteractive -and $Host.Name -eq ''ConsoleHost'' -and (Get-Command fastfetch -ErrorAction SilentlyContinue)) { fastfetch }' + "`r`n"
    } else { '' }
    $block = '# >>> ryoku >>>' + "`r`n" +
        '$ryokuArgs = [Environment]::GetCommandLineArgs()' + "`r`n" +
        '$ryokuInteractive = ($ryokuArgs -match ''^[-/]noe'') -or -not ($ryokuArgs -match ''^[-/](c|co|com|comm|comma|comman|command|f|fi|fil|file|noni\w*|e|ec|en|enc\w*)$'')' + "`r`n" +
        'if ($ryokuInteractive -and (Get-Command starship -ErrorAction SilentlyContinue)) { Invoke-Expression (&starship init powershell) }' + "`r`n" +
        $line +
        'Remove-Variable ryokuArgs, ryokuInteractive' + "`r`n" +
        '# <<< ryoku <<<'
    foreach ($pf in Get-RyokuProfilePaths) {
        New-Item -ItemType Directory -Force (Split-Path $pf) | Out-Null
        $cur = ''
        if (Test-Path -LiteralPath $pf) { $cur = Get-Content -LiteralPath $pf -Raw }
        if ($null -eq $cur) { $cur = '' }
        if ($cur -match '# >>> ryoku >>>') {
            $cur = [regex]::Replace($cur, '(?s)# >>> ryoku >>>.*?# <<< ryoku <<<', [System.Text.RegularExpressions.MatchEvaluator] { param($m) $block.Trim() })
        } else {
            if ($cur) { Copy-Item -LiteralPath $pf "$pf.bak-ryoku" -Force }
            $cur = ($cur.TrimEnd() + "`r`n`r`n" + $block.Trim() + "`r`n").TrimStart()
        }
        Set-Content -LiteralPath $pf -Value $cur -Encoding UTF8
        $pf
    }
}
