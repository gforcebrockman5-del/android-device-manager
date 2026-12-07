$ErrorActionPreference = 'Stop'

function Quote-FmWindows([string]$Value) {
    '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Quote-FmRemote([string]$Value) {
    $escape = -join [char[]]@(39,34,39,34,39)
    "'" + $Value.Replace("'", $escape) + "'"
}

function Invoke-FmAdb($Adb, [string[]]$Arguments, [int]$Timeout = 10000, $Control) {
    $p = New-Object Diagnostics.Process
    try {
        $p.StartInfo.FileName = $Adb
        $p.StartInfo.Arguments = ($Arguments | ForEach-Object { Quote-FmWindows $_ }) -join ' '
        $p.StartInfo.UseShellExecute = $false
        $p.StartInfo.CreateNoWindow = $true
        $p.StartInfo.RedirectStandardOutput = $true
        $p.StartInfo.RedirectStandardError = $true
        $p.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $p.StartInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
        if ($Control -and $Control.Cancel) { throw [OperationCanceledException]::new() }
        [void]$p.Start()
        $stdout = $p.StandardOutput.ReadToEndAsync()
        $stderr = $p.StandardError.ReadToEndAsync()
        $deadline = [datetime]::UtcNow.AddMilliseconds($Timeout)
        while (-not $p.WaitForExit(100)) {
            if ($Control -and $Control.Cancel) {
                $p.Kill()
                $p.WaitForExit()
                throw [OperationCanceledException]::new()
            }
            if ($Timeout -gt 0 -and [datetime]::UtcNow -gt $deadline) {
                $p.Kill()
                $p.WaitForExit()
                throw 'ADB did not respond in time.'
            }
        }
        $output = $stdout.GetAwaiter().GetResult()
        $errorText = $stderr.GetAwaiter().GetResult()
        if ($p.ExitCode -ne 0) {
            $detail = ($errorText + ' ' + $output).Trim()
            throw "ADB exited with code $($p.ExitCode). $detail"
        }
        $output
    } finally { $p.Dispose() }
}

function Invoke-FmRemoteChecked($Adb, [string]$Serial, [string]$Command, [int]$Timeout = 10000, $Control) {
    if ($Serial -notmatch '^[A-Za-z0-9_.:%\-\[\]]+$') { throw 'Invalid ADB serial.' }
    Invoke-FmAdb $Adb @('-s', $Serial, 'shell', '-T', $Command) $Timeout $Control
}
function Join-FmPath([bool]$Remote, [string]$Parent, [string]$Name) {
    if ($Remote) { return $Parent.TrimEnd('/') + '/' + $Name }
    [IO.Path]::Combine($Parent, $Name)
}

function Get-FmParent([bool]$Remote, [string]$Path) {
    if ($Remote) {
        $last = $Path.TrimEnd('/').LastIndexOf('/')
        if ($last -le 0) { return '/' }
        return $Path.Substring(0, $last)
    }
    $parent = [IO.Directory]::GetParent($Path)
    if ($parent) { $parent.FullName } else { $Path }
}

function Get-FmName([bool]$Remote, [string]$Path) {
    if ($Remote) { return $Path.TrimEnd('/').Split('/')[-1] }
    [IO.Path]::GetFileName($Path.TrimEnd('\', '/'))
}

function Assert-FmName([string]$Name, [bool]$Remote) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name -in '.', '..' -or $Name.Contains('/') -or
        $Name.IndexOf([char]0) -ge 0) { throw 'Enter a single file or directory name.' }
    if (-not $Remote -and ($Name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
        $Name -match '[ .]$|^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)')) {
        throw 'This filename cannot be represented on Windows. Choose Rename.'
    }
}

function Get-FmRemoteEntries($Adb, $Serial, [string]$Path) {
    $q = Quote-FmRemote $Path
    $script = 'd=' + $q + '; (cd -- "$d" && [ -r . ] && [ -x . ]) || { echo "Directory is inaccessible"; false; }; ' +
        'if [ -d "$d" ] && [ -r "$d" ] && [ -x "$d" ]; then ' +
        'for p in "$d"/* "$d"/.[!.]* "$d"/..?*; do [ -e "$p" ] || [ -L "$p" ] || continue; ' +
        'm=$(stat -c "%f %s %Y" -- "$p" 2>/dev/null) || continue; printf "%s\000%s\000" "${p##*/}" "$m"; done; else false; fi'
    $raw = Invoke-FmRemoteChecked $Adb $Serial $script
    $parts = $raw.Split([char]0)
    for ($i = 0; $i + 1 -lt $parts.Count; $i += 2) {
        if ($parts[$i+1] -notmatch '^([0-9a-fA-F]+) (\d+) (-?\d+)$') { throw 'Unexpected Android directory listing.' }
        $kind = switch ([Convert]::ToInt32($Matches[1],16) -band 0xf000) {
            0x4000 { 'Folder' } 0x8000 { 'File' } 0xa000 { 'Link' } default { 'Special' }
        }
        $bytes = if ($kind -eq 'File') { [long]$Matches[2] } else { $null }
        [pscustomobject]@{Name=$parts[$i]; Path=(Join-FmPath $true $Path $parts[$i]); Kind=$kind; Bytes=$bytes;
            Date=[DateTimeOffset]::FromUnixTimeSeconds([long]$Matches[3]).LocalDateTime}
    }
}

function Get-FmLocalEntries([string]$Path) {
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop) {
        $kind = if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { 'Link' }
            elseif ($item.PSIsContainer) { 'Folder' } else { 'File' }
        [pscustomobject]@{Name=$item.Name; Path=$item.FullName; Kind=$kind;
            Bytes=if($kind -eq 'File'){ $item.Length }else{ $null }; Date=$item.LastWriteTime}
    }
}

function Test-FmRemoteExists($Adb,$Serial,$Path) {
    $q = Quote-FmRemote $Path
    $result = Invoke-FmRemoteChecked $Adb $Serial "if [ -e $q ] || [ -L $q ]; then printf yes; else printf no; fi"
    $result -eq 'yes'
}

function Get-FmRemoteFileInfo($Adb,$Serial,$Path,[bool]$Hash,$Control) {
    $q = Quote-FmRemote $Path
    $length = Invoke-FmRemoteChecked $Adb $Serial "stat -c %s -- $q" 10000 $Control
    $digest = if ($Hash) {
        # Hash stdin so the result is independent of filename escaping.
        $result = Invoke-FmRemoteChecked $Adb $Serial "sha256sum < $q" 0 $Control
        if ($result -notmatch '^([0-9a-fA-F]{64})\s') { throw 'Android SHA-256 was unavailable.' }
        $Matches[1]
    }
    [pscustomobject]@{Bytes=[long]$length.Trim(); Hash=$digest}
}

function Invoke-FmTransfer($Adb, $Job, $Control) {
    $push = $Job.Direction -eq 'Push'
    $target = $Job.Destination
    $stage = Join-FmPath $push (Get-FmParent $push $target) ('.adm-transfer-' + [guid]::NewGuid().ToString('N'))
    $stageShown = $false
    try {
        $sourceInfo = $null
        if ($Job.Kind -eq 'File') {
            $sourceInfo = if ($push) {
                [pscustomobject]@{Bytes=(Get-Item -LiteralPath $Job.Source).Length;
                    Hash=if($Job.Verify){(Get-FileHash -LiteralPath $Job.Source -Algorithm SHA256).Hash}}
            } else { Get-FmRemoteFileInfo $Adb $Job.Serial $Job.Source $Job.Verify $Control }
        }
        $stageShown = $true
        $adbArgs = if ($push) {@('-s',$Job.Serial,'push',$Job.Source,$stage)}
            else {@('-s',$Job.Serial,'pull',$Job.Source,$stage)}
        [void](Invoke-FmAdb $Adb $adbArgs 0 $Control)
        if ($sourceInfo) {
            $destinationInfo = if ($push) { Get-FmRemoteFileInfo $Adb $Job.Serial $stage $Job.Verify $Control }
                else { [pscustomobject]@{Bytes=(Get-Item -LiteralPath $stage).Length;
                    Hash=if($Job.Verify){(Get-FileHash -LiteralPath $stage -Algorithm SHA256).Hash}} }
            if ($sourceInfo.Bytes -ne $destinationInfo.Bytes -or ($Job.Verify -and $sourceInfo.Hash -ne $destinationInfo.Hash)) {
                throw 'The staged file failed integrity verification.'
            }
        }
        if ($Control.Cancel) { throw [OperationCanceledException]::new() }
        if ($push) {
            $src = Quote-FmRemote $stage
            $dest = Quote-FmRemote $target
            $guard = if ($Job.Overwrite) { "if [ -d $dest ] || [ -L $dest ]; then echo 'Destination became a directory or link'; false; else mv -fT -- $src $dest; fi" }
                else { "if [ -e $dest ] || [ -L $dest ]; then echo 'Destination already exists'; false; else mv -nT -- $src $dest && [ ! -e $src ]; fi" }
            [void](Invoke-FmRemoteChecked $Adb $Job.Serial $guard)
        } elseif ($Job.Overwrite) {
            $existing = Get-Item -LiteralPath $target -Force
            if ($existing.PSIsContainer -or ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Destination became a directory or link.'
            }
            [IO.File]::Replace($stage,$target,[System.Management.Automation.Language.NullString]::Value)
        } elseif ($Job.Kind -eq 'Folder') { [IO.Directory]::Move($stage,$target) }
        else { [IO.File]::Move($stage,$target) }
        $stageShown = $false
        [pscustomobject]@{State=if($Job.Verify -and $sourceInfo){'SHA-256 verified'}elseif($sourceInfo){'Size checked'}else{'ADB completed'}; Detail=''; Bytes=if($sourceInfo){$sourceInfo.Bytes}}
    } catch {
        $detail = $_.Exception.Message
        if ($stageShown) { $detail += " A partial or staged copy may remain at $stage." }
        [pscustomobject]@{State=if($_.Exception -is [OperationCanceledException]){'Canceled'}else{'Failed'}; Detail=$detail; Bytes=$null}
    }
}
