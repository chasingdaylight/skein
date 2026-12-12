# skein's completion for PowerShell. Load it in your profile ($PROFILE):
#   skein completion powershell | Out-String | Invoke-Expression
# It asks `skein __complete` for the candidates, giving it the words typed
# so far on standard input, one a line; ":files" asks for the shell's own.
Register-ArgumentCompleter -Native -CommandName skein, skein.exe -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $elements = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition })
    $program = $elements[0].ToString()
    $words = @($elements | Select-Object -Skip 1 | ForEach-Object { $_.ToString() })
    # after a space, the word being completed is still empty
    if ($wordToComplete -eq '') { $words += '' }
    $out = @($words | & $program __complete 2> $null)
    if ($out.Count -gt 0 -and $out[0] -eq ':files') {
        [System.Management.Automation.CompletionCompleters]::CompleteFilename($wordToComplete)
        return
    }
    $out | Where-Object { $_ -ne '' } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
