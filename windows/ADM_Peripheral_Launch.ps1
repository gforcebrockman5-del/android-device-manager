function Open-PeripheralManager($Device) {
    if(-not $Device){return}
    $target=Get-Target $Device (Get-Connected) -ConnectWifi
    if(-not $target){Write-Host 'Connect and authorize the selected device first.';Pause-Menu;return}
    $folder=Split-Path -Parent $env:ADM_SELF
    $entry=Join-Path $folder 'peripheral\manager.py'
    if(-not (Test-Path -LiteralPath $entry)){$entry=Join-Path (Split-Path -Parent $folder) 'peripheral\manager.py'}
    if(-not (Test-Path -LiteralPath $entry)){Write-Host 'Keep the peripheral folder beside ADM.';Pause-Menu;return}
    $runtime=if($env:ADM_PYTHON){$env:ADM_PYTHON}else{
        (Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    }
    if(-not $runtime -or -not (Test-Path -LiteralPath $runtime)){
        Write-Host 'Peripheral Manager needs Python 3 with Tk. Set ADM_PYTHON to its python.exe if needed.'
        Pause-Menu
        return
    }
    $arguments=@($entry,'--adb',$adb,'--serial',$target.Serial,'--name',$Device.Name,'--profile-id',$Device.Id)
    $quoted=($arguments | ForEach-Object { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    Start-Process -FilePath $runtime -ArgumentList $quoted -WindowStyle Hidden
}
