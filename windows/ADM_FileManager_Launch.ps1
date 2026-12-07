function Open-FileManager($Saved=$null) {
    $moduleDirectory=Split-Path -Parent $env:ADM_SELF
    $module=Join-Path $moduleDirectory 'ADM_FileManager.ps1'
    $core=Join-Path $moduleDirectory 'ADM_FileManager_Adb.ps1'
    if(!(Test-Path -LiteralPath $module) -or !(Test-Path -LiteralPath $core)){
        Write-Host 'Keep the File Manager modules beside the launcher.';Pause-Menu;return
    }
    $available=Get-Connected
    $selected=''
    if($Saved){
        $target=Get-Target $Saved $available -ConnectWifi
        if(!$target){Write-Host 'This device is unavailable or has not authorized ADB.';Pause-Menu;return}
        $selected=$target.Serial
        $available[$target.Serial]=$target
    }elseif($script:devices.Count){
        Write-Host 'Press Enter for connected devices, or choose a saved device.'
        for($i=0;$i -lt $script:devices.Count;$i++){Write-Host ("[{0}] {1}" -f ($i+1),$script:devices[$i].Name)}
        $answer=Read-CameraMenuInput 'Saved device (optional)'
        if($answer){
            $number=0
            if(![int]::TryParse($answer,[ref]$number) -or $number -lt 1 -or $number -gt $script:devices.Count){return}
            Open-FileManager $script:devices[$number-1];return
        }
    }
    $devices=@(foreach($present in ($available.Values | Sort-Object @{Expression={$_.Transport -ne 'USB'}},Serial)){
        $registration=$script:devices | Where-Object {$_.USB -eq $present.Serial -or $_.WiFi -eq $present.Serial} | Select-Object -First 1
        [pscustomobject]@{Serial=$present.Serial;Transport=$present.Transport;
            Name=if($registration){$registration.Name}else{$present.Model}}
    })
    if(!$devices.Count){Write-Host 'No authorized devices. Check USB authorization or use a saved wireless endpoint.';Pause-Menu;return}
    $contextPath=Join-Path ([IO.Path]::GetTempPath()) ('adm-fm-'+[guid]::NewGuid().ToString('N')+'.json')
    $context=[pscustomobject]@{Adb=$adb;ModuleDirectory=$moduleDirectory;Devices=$devices;
        Selected=$selected;Preferences=$registry+'.file-manager.json'}
    [IO.File]::WriteAllText($contextPath,(ConvertTo-Json $context -Depth 5))
    $command="& ([scriptblock]::Create([IO.File]::ReadAllText('"+$module.Replace("'","''")+"'))) -ContextFile '"+$contextPath.Replace("'","''")+"'"
    Start-Process powershell.exe -ArgumentList @('-NoProfile','-STA','-Command',$command)
}
