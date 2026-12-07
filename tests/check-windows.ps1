$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Get-ChildItem "$root\windows" -File | Where-Object Extension -in '.ps1','.bat' | ForEach-Object {
    $source=[IO.File]::ReadAllText($_.FullName)
    if($_.Extension -eq '.bat'){
        $marker=[regex]::Match($source,'(?m)^:__MANAGER_PS__\r?$')
        if(-not $marker.Success){throw 'Missing PowerShell entry marker'}
        $source=$source.Substring($marker.Index+$marker.Length)
    }
    $tokens=$null
    $errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
    if($errors){throw "$($_.Name) $errors"}
}
'Windows scripts parse successfully.'
