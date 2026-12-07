function Start-AdmPanel($Device,[string]$Mode) {
    if(-not $Device){return}
    $target=Get-Target $Device (Get-Connected) -ConnectWifi
    if(-not $target){Write-Host 'Connect and authorize the selected device first.';Pause-Menu;return}
    $folder=Split-Path -Parent $env:ADM_SELF
    $entry=Join-Path $folder 'peripheral\component.py'
    if(-not (Test-Path -LiteralPath $entry)){$entry=Join-Path (Split-Path -Parent $folder) 'peripheral\component.py'}
    if(-not (Test-Path -LiteralPath $entry)){Write-Host 'Re-extract the peripheral folder beside ADM.';Pause-Menu;return}
    $runtime=Join-Path $folder 'runtime\python.exe'
    if(-not (Test-Path -LiteralPath $runtime) -and $env:ADM_PYTHON -and $env:ADM_PYTHON -notmatch '\\WindowsApps\\'){$runtime=$env:ADM_PYTHON}
    if(-not $runtime -or -not (Test-Path -LiteralPath $runtime)){
        Write-Host 'ADM graphical runtime is missing. Re-extract the complete preview package.'
        Pause-Menu
        return
    }
    $ready=Join-Path ([IO.Path]::GetTempPath()) ('adm-start-'+[guid]::NewGuid().ToString('N'))
    $arguments=@('-s',$entry,$Mode,'--startup-file',$ready,'--adb',$adb,'--serial',$target.Serial,'--name',$Device.Name,'--profile-id',$Device.Id)
    if($Mode -eq 'gaming'){$arguments+=@('--scrcpy',$scrcpy,'--transport',$target.Transport)}
    $quoted=($arguments | ForEach-Object { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    $process=New-Object Diagnostics.Process
    try{
        $process.StartInfo.FileName=$runtime
        $process.StartInfo.Arguments=$quoted
        $process.StartInfo.WorkingDirectory=$folder
        $process.StartInfo.UseShellExecute=$false
        $process.StartInfo.CreateNoWindow=$true
        $process.StartInfo.RedirectStandardOutput=$true
        $process.StartInfo.RedirectStandardError=$true
        [void]$process.Start()
        $out=$process.StandardOutput.ReadToEndAsync()
        $err=$process.StandardError.ReadToEndAsync()
        $deadline=[datetime]::UtcNow.AddSeconds(12)
        while(-not $process.HasExited -and [datetime]::UtcNow -lt $deadline){
            if(Test-Path -LiteralPath $ready){return}
            Update-Cameras
            Start-Sleep -Milliseconds 100
        }
        if(Test-Path -LiteralPath $ready){return}
        if($process.HasExited){
            [void]$out.GetAwaiter().GetResult()
            $detail=$err.GetAwaiter().GetResult()
            $cause=if($detail -match '(?i)python|tcl|tk|dll'){'Check that the bundled Python and Tcl/Tk files were extracted.'}else{'Check the component files and your configured scrcpy version.'}
            throw "Startup exit $($process.ExitCode). $cause"
        }
        $process.Kill()
        throw 'Timed out waiting for the graphical component. Re-extract the package and try again.'
    }catch{
        $reason=$_.Exception.Message
        if($reason -notmatch '^(Startup exit|Timed out)'){$reason='Windows could not start the graphical runtime. Re-extract ADM.'}
        Write-Host "$Mode failed to start. $reason" -ForegroundColor Yellow
        try{
            $directory=Join-Path $env:LOCALAPPDATA 'adm-universal'
            [void][IO.Directory]::CreateDirectory($directory)
            $log=Join-Path $directory 'startup.log'
            if((Test-Path $log) -and (Get-Item $log).Length -ge 32768){[IO.File]::WriteAllText($log,'')}
            [IO.File]::AppendAllText($log,[datetime]::UtcNow.ToString('s')+" $Mode - $reason"+[Environment]::NewLine)
            Write-Host 'See ADM startup.log in Local AppData.'
        }catch{}
        Pause-Menu
    }finally{
        $process.Dispose()
        if(Test-Path -LiteralPath $ready){[IO.File]::Delete($ready)}
    }
}

function Open-PeripheralManager($Device){Start-AdmPanel $Device 'manager'}
function Open-GamingMode($Device){Start-AdmPanel $Device 'gaming'}
