@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Android Device Manager

rem Locate scrcpy and adb. The batch file should live in the scrcpy folder.
cd /d "%~dp0"
if exist "scrcpy.exe" if exist "adb.exe" goto init
if exist "tools\scrcpy\scrcpy.exe" if exist "tools\scrcpy\adb.exe" (
    cd /d "%~dp0tools\scrcpy"
    goto init
)
if defined ADM_SCRCPY_DIR cd /d "%ADM_SCRCPY_DIR%" 2>nul
if exist "scrcpy.exe" if exist "adb.exe" goto init
echo ERROR: Cannot locate scrcpy.exe and adb.exe.
echo Extract the complete upstream scrcpy distribution into tools\scrcpy or set ADM_SCRCPY_DIR.
pause
exit /b 1

:init
set "ADM_SELF=%~f0"
powershell.exe -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; $source=[IO.File]::ReadAllText($env:ADM_SELF); $marker=[regex]::Match($source,'(?m)^:__MANAGER_PS__\r?$'); if(-not $marker.Success){exit 255}; & ([scriptblock]::Create($source.Substring($marker.Index+$marker.Length)))"
if errorlevel 1 (
  echo.
  echo Universal 1.2 could not start or stopped unexpectedly. See the error above.
  pause
)
exit /b

:__MANAGER_PS__

$ErrorActionPreference='Stop'
try {
    $adb=Join-Path (Get-Location).Path 'adb.exe'
    $scrcpy=Join-Path (Get-Location).Path 'scrcpy.exe'
    $metadata=Join-Path (Split-Path -Parent $env:ADM_SELF) 'adm-version.json'
    if(-not (Test-Path -LiteralPath $metadata)){$metadata=Join-Path (Split-Path -Parent (Split-Path -Parent $env:ADM_SELF)) 'adm-version.json'}
    $buildLabel='Android Device Manager Universal'
    if(Test-Path -LiteralPath $metadata){$v=[IO.File]::ReadAllText($metadata) | ConvertFrom-Json;$buildLabel+=' '+$v.universal+' '+$v.channel}
    try{[Console]::Title=$buildLabel}catch{}
    $registry=Join-Path (Split-Path -Parent $env:ADM_SELF) 'adm-universal-devices.json'
    $wirelessAttempts=@{}
    $history=@{}
    $capacity=@{}
    $cameraScript=Join-Path (Split-Path -Parent $env:ADM_SELF) 'Android_Device_Manager_Universal_Camera.ps1'
    . ([scriptblock]::Create([IO.File]::ReadAllText($cameraScript)))
    function Run-Adb([string]$Arguments,[int]$Timeout=3000) {
        $p=New-Object System.Diagnostics.Process
        try {
            $p.StartInfo.FileName=$adb
            $p.StartInfo.Arguments=$Arguments
            $p.StartInfo.UseShellExecute=$false
            $p.StartInfo.CreateNoWindow=$true
            $p.StartInfo.RedirectStandardOutput=$true
            $p.StartInfo.RedirectStandardError=$true
            [void]$p.Start()
            $out=$p.StandardOutput.ReadToEndAsync()
            $err=$p.StandardError.ReadToEndAsync()
            if(-not $p.WaitForExit($Timeout)) { try{$p.Kill()}catch{}; return $null }
            if($p.ExitCode -ne 0){return $null}
            return $out.GetAwaiter().GetResult()
        } catch { return $null } finally { $p.Dispose() }
    }
    function Field([string]$raw,[string]$name) {
        if(-not $raw){return $null}
        $m=[regex]::Match($raw,'(?m)^\s*'+[regex]::Escape($name)+'\s*:\s*(-?\d+)\s*$')
        if($m.Success){return [double]$m.Groups[1].Value}
        return $null
    }
    function Fit([string]$str,[int]$width){
        if($str.Length -gt $width){return $str.Substring(0,$width)}
        return $str.PadRight($width)
    }

    function Save-Registry {
        $temp=$registry+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        $json=ConvertTo-Json -InputObject @($script:devices) -Depth 5
        try {
            [IO.File]::WriteAllText($temp,$json,(New-Object System.Text.UTF8Encoding($false)))
            if(Test-Path -LiteralPath $registry){[IO.File]::Replace($temp,$registry,($registry+'.bak'))}
            else{[IO.File]::Move($temp,$registry)}
        } finally { if(Test-Path -LiteralPath $temp){[IO.File]::Delete($temp)} }
    }
    function Safe-Serial([string]$s){return ($s -match '^[A-Za-z0-9_.:%\-\[\]]+$')}
    function Safe-Wifi([string]$s){
        if(-not $s){return $true}
        if($s -match '^[A-Za-z0-9_.-]+\._adb-tls-connect\._tcp\.?$'){return $true}
        return ($s -match '^(?:[A-Za-z0-9][A-Za-z0-9.\-]*|\[[0-9A-Fa-f:]+\]):\d{1,5}$' -and [int]($s.Split(':')[-1]) -ge 1 -and [int]($s.Split(':')[-1]) -le 65535)
    }
    function Pause-Menu { [void](Read-CameraMenuInput 'Press Enter to return') }
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path (Split-Path -Parent $env:ADM_SELF) 'ADM_Transport.ps1'))))
    $telemetryArchive=@{}
    function Get-Connected {
        $map=@{};$raw=[string](Run-Adb 'devices -l' 4000);$seen=@{}
        foreach($line in ($raw -split '\r?\n')){
            if($line -notmatch '^(\S+)\s+device(?:\s|$)'){continue}
            $serial=$Matches[1];if(-not (Safe-Serial $serial)){continue}
            $model='Android';if($line -match '\bmodel:(\S+)'){$model=$Matches[1]}
            $key=$null
            if($line -match '\btransport_id:(\d+)'){$key=$serial+'|'+$Matches[1]}
            $identity=if($key -and $script:transportFacts.ContainsKey($key)){$script:transportFacts[$key]}else{Get-HardwareIdentity $serial}
            if($key -and $identity){$script:transportFacts[$key]=$identity;$seen[$key]=$true}
            $map[$serial]=[pscustomobject]@{
                Serial=$serial;Model=$model;HardwareId=$identity;ProfileId=''
                Transport=if($serial -match ':|\._adb'){'WiFi'}else{'USB'}
            }
        }
        foreach($key in @($script:transportFacts.Keys)){if(-not $seen.ContainsKey($key)){$script:transportFacts.Remove($key)}}
        $added=@()
        foreach($device in $script:devices){
            $usb=$map[[string]$device.USB]
            if(-not $device.HardwareId -and $usb -and $usb.Transport -eq 'USB' -and $usb.HardwareId -and
                @($map.Values | Where-Object {$_.Transport -eq 'USB' -and $_.HardwareId -ceq $usb.HardwareId}).Count -eq 1 -and
                -not ($script:devices | Where-Object {$_.Id -ne $device.Id -and $_.HardwareId -ceq $usb.HardwareId})){
                $device | Add-Member -NotePropertyName HardwareId -NotePropertyValue $usb.HardwareId -Force
                $added+=$device
            }
            foreach($alias in (Get-VerifiedAliases $device $map)){
                if(-not ($script:devices | Where-Object {$_.Id -ne $device.Id -and $_.WiFi -eq $alias.Serial})){
                    $alias.ProfileId=$device.Id
                }
            }
        }
        if($added.Count){
            try{Save-Registry}catch{
                foreach($device in $added){$device.PSObject.Properties.Remove('HardwareId')}
                Write-Warning 'The verified hardware identity could not be saved.'
            }
        }
        foreach($device in $script:devices){Update-VerifiedStandby $device $map}
        return $map
    }
    function Get-Target($d,[hashtable]$connected,[switch]$ConnectWifi,[string]$Preference){
        $preferred=if($Preference -and $Preference -ne 'Auto'){$Preference}else{$d.TransportPreference}
        $usb=$connected[[string]$d.USB]
        $wifi=$connected[[string]$d.WiFi]
        if($usb -and $d.HardwareId -and $usb.HardwareId -cne $d.HardwareId){$usb=$null}
        if($wifi -and $d.HardwareId -and $wifi.HardwareId -cne $d.HardwareId){$wifi=$null}
        if($preferred -ne 'WiFi' -and $usb){return $usb}
        if($preferred -eq 'USB'){return}
        if($wifi){return $wifi}
        $other=$connected.Values | Where-Object ProfileId -eq $d.Id | Sort-Object Serial | Select-Object -First 1
        if($other){return $other}
        $expected=$d.HardwareId
        if(-not $ConnectWifi){return}
        $candidates=@()
        if($expected){
            $mdns=[string](Run-Adb 'mdns services' 1000)
            foreach($line in ($mdns -split '\r?\n')){
                if($line -match ('(?i)^adb-'+[regex]::Escape($expected)+'-\S+\s+_adb-tls-connect\._tcp\.?\s+(\S+)')){
                    $candidates+=$Matches[1]
                }
            }
        }
        if($d.WiFi -and (Safe-Wifi $d.WiFi) -and $d.WiFi.Contains(':')){$candidates+=$d.WiFi}
        if($usb -and $expected -and $d.WiFi -match ':(\d{1,5})$'){
            $port=[int]$Matches[1]
            $peers=@(Get-ReachableAndroidAddresses $usb.Serial)
            if($peers.Count -eq 1){$candidates+=(Format-TransportAddress $peers[0].Address $port)}
        }
        foreach($endpoint in @($candidates | Select-Object -Unique)){
            if(-not (Safe-Wifi $endpoint) -or -not $endpoint.Contains(':')){continue}
            if($script:devices | Where-Object {$_.Id -ne $d.Id -and $_.WiFi -eq $endpoint}){continue}
            [void](Run-Adb ('connect '+$endpoint) 2500)
            $identity=Get-HardwareIdentity $endpoint
            if($expected -and $identity -cne $expected){continue}
            $state=[string](Run-Adb "-s $endpoint get-state" 1200)
            if($state.Trim() -ne 'device'){continue}
            if($expected -and $endpoint -ne $d.WiFi){
                $previous=$d.WiFi;$d.WiFi=$endpoint
                try{Save-Registry}catch{$d.WiFi=$previous;Write-Warning 'Validated connection could not be saved.'}
            }
            return [pscustomobject]@{Serial=$endpoint;Model=$d.Name;Transport='WiFi';HardwareId=$identity}
        }
    }
    function Pick-Device {
        if($script:devices.Count -eq 0){Write-Host 'No saved devices. Use Add.';Pause-Menu;return $null}
        for($i=0;$i -lt $script:devices.Count;$i++){Write-Host ('[{0}] {1}' -f ($i+1),$script:devices[$i].Name)}
        $v=Read-CameraMenuInput 'Device number (Enter cancels)';$n=0
        if([int]::TryParse($v,[ref]$n) -and $n -ge 1 -and $n -le $script:devices.Count){return $script:devices[$n-1]}
        return $null
    }
    function Read-Value([string]$prompt,[string]$old){$v=Read-CameraMenuInput "$prompt [$old] (Enter keeps; - clears)";if($v -eq '-'){return ''};if(-not $v){return $old};return $v.Trim()}
    function Edit-Device($d){
        $name=Read-Value 'Name' $d.Name
        $usb=Read-Value 'USB serial' $d.USB
        $wifi=Read-Value 'Wireless address:port' $d.WiFi
        if(-not $name -or $name -match '["\r\n]' -or ($usb -and -not(Safe-Serial $usb)) -or -not(Safe-Wifi $wifi) -or (-not $usb -and -not $wifi)){Write-Host 'Invalid device fields. No changes saved.';Pause-Menu;return}
        foreach($other in $script:devices){if($other.Id -ne $d.Id -and (($usb -and $other.USB -eq $usb) -or ($wifi -and $other.WiFi -eq $wifi))){Write-Host 'That endpoint is already registered.';Pause-Menu;return}}
        if($d.HardwareId){
            $connected=Get-Connected
            foreach($endpoint in @($usb,$wifi)){
                if($endpoint -and $connected[$endpoint] -and $connected[$endpoint].HardwareId -cne $d.HardwareId){
                    Write-Host 'An online endpoint does not match this saved hardware identity.';Pause-Menu;return
                }
            }
        }
        $d.Name=$name;$d.USB=$usb;$d.WiFi=$wifi
        Save-Registry
    }
    function Add-Device {
        $map=Get-Connected
        $used=@();foreach($d in $script:devices){$used+=@($d.USB,$d.WiFi)}
        $options=@($map.Values | Where-Object {
            $candidate=$_
            if($used -contains $candidate.Serial -or $candidate.ProfileId){return $false}
            if($candidate.Transport -ne 'WiFi' -or -not $candidate.HardwareId){return $true}
            $usbCount=@($map.Values | Where-Object {$_.Transport -eq 'USB' -and $_.HardwareId -ceq $candidate.HardwareId}).Count
            $wifiCount=@($map.Values | Where-Object {$_.Transport -eq 'WiFi' -and $_.HardwareId -ceq $candidate.HardwareId}).Count
            return ($usbCount -ne 1 -or $wifiCount -ne 1)
        } | Sort-Object Transport,Serial)
        if($options.Count -eq 0){Write-Host 'No unregistered authorized devices. Connect USB and approve debugging, or connect a known wireless endpoint first.';Pause-Menu;return}
        for($i=0;$i -lt $options.Count;$i++){Write-Host ('[{0}] {1}  {2}  {3}' -f ($i+1),$options[$i].Model,$options[$i].Transport,$options[$i].Serial)}
        $v=Read-CameraMenuInput 'Device number (Enter cancels)';$n=0
        if(-not [int]::TryParse($v,[ref]$n) -or $n -lt 1 -or $n -gt $options.Count){return}
        $o=$options[$n-1];$name=Read-CameraMenuInput ('Name ['+$o.Model+']');if(-not $name){$name=$o.Model}
        if([string]::IsNullOrWhiteSpace($name) -or $name -match '["\r\n]'){Write-Host 'Invalid name.';Pause-Menu;return}
        $usb='';$wifi=''
        if($o.Transport -eq 'USB'){$usb=$o.Serial;$wifi=(Read-CameraMenuInput 'Optional wireless IP:port (Enter skips)').Trim()}
        else{$wifi=$o.Serial;$usb=(Read-CameraMenuInput 'Optional USB serial (Enter skips)').Trim()}
        if(($usb -and -not(Safe-Serial $usb)) -or (-not(Safe-Wifi $wifi)) -or ($usb -and $used -contains $usb) -or ($wifi -and $used -contains $wifi)){Write-Host 'Invalid or already registered endpoint.';Pause-Menu;return}
        $d=[pscustomobject]@{Id=[guid]::NewGuid().ToString('N');Name=$name;USB=$usb;WiFi=$wifi;RearTitle=($name+' Rear Camera');FrontTitle=($name+' Front Camera');UsbRes='1920x1080';WifiRes='1920x1080';UsbRate='20M';WifiRate='15M';FrontRes='1920x1080';UsbFrontRate='20M';WifiFrontRate='10M';Fps=30}
        $script:devices=@($script:devices)+@($d);Save-Registry
        Write-Host 'Registered. New devices default to 1080p until you configure their capabilities.';Pause-Menu
    }
    function Start-Device($d,[string]$mode){
        if(-not $d){Write-Host 'Device not registered.';Pause-Menu;return}
        if($mode -in 'rear','front'){
            $facing=if($mode -eq 'rear'){'back'}else{'front'}
            try { Open-ManagedCamera $d $facing }
            catch { Write-Host $_.Exception.Message -ForegroundColor Yellow; Pause-Menu }
            return
        }
        $t=Get-Target $d (Get-Connected) -ConnectWifi
        if(-not $t){Write-Host 'Device unavailable. Check USB authorization and wireless debugging.';Pause-Menu;return}
        $serial=$t.Serial
        Write-Host ('Using '+$t.Transport+' for '+$d.Name)
        if($mode -eq 'shell'){Start-Process -FilePath 'cmd.exe' -ArgumentList ("/k title ADM - Android Device Shell - $serial && adb.exe -s $serial shell");return}
        if($mode -eq 'modes'){& $scrcpy -s $serial --list-cameras; & $scrcpy -s $serial --list-camera-sizes;Pause-Menu;return}

        if($mode -eq 'screen'){Start-Process -FilePath $scrcpy -ArgumentList @('-s',$serial,('--window-title="'+$d.Name+'"'));return}
    }
    function Quality($d){
        Write-Host 'Use a size reported by List Camera Modes. Rates use M, e.g. 20M.'
        $ur=Read-Value 'USB rear resolution' $d.UsbRes;$wr=Read-Value 'WiFi rear resolution' $d.WifiRes;$fr=Read-Value 'Front resolution' $d.FrontRes
        $ub=Read-Value 'USB rear bitrate' $d.UsbRate;$wb=Read-Value 'WiFi rear bitrate' $d.WifiRate;$uf=Read-Value 'USB front bitrate' $d.UsbFrontRate;$wf=Read-Value 'WiFi front bitrate' $d.WifiFrontRate;$fps=Read-Value 'FPS' ([string]$d.Fps)
        if(@(@($ur,$wr,$fr) | Where-Object {$_ -notmatch '^\d{2,5}x\d{2,5}$'}).Count -gt 0 -or @(@($ub,$wb,$uf,$wf) | Where-Object {$_ -notmatch '^[1-9]\d{0,2}M$'}).Count -gt 0 -or $fps -notmatch '^[1-9]\d{0,2}$'){Write-Host 'Invalid profile. No changes made.';Pause-Menu;return}
        $d.UsbRes=$ur;$d.WifiRes=$wr;$d.FrontRes=$fr;$d.UsbRate=$ub;$d.WifiRate=$wb;$d.UsbFrontRate=$uf;$d.WifiFrontRate=$wf;$d.Fps=[int]$fps;Save-Registry
    }
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path (Split-Path -Parent $env:ADM_SELF) 'ADM_FileManager_Launch.ps1'))))
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path (Split-Path -Parent $env:ADM_SELF) 'ADM_Peripheral_Launch.ps1'))))
    function Device-Menu($d){
        while($true){Clear-Host;Write-Host $d.Name;Write-Host '[1] Screen  [2] Rear  [3] Front  [4] Android shell';Write-Host '[5] Camera modes  [6] Wireless setup  [7] Quality  [F] File Manager  [P] Peripheral Manager  [G] Gaming (PC -> Android)';Write-Host '[N] Diagnostics  [V] Transport preference  [M] Merge verified profiles  [B] Back'
            switch((Read-CameraMenuInput 'Select').ToUpperInvariant()){'1'{Start-Device $d screen};'2'{Start-Device $d rear};'3'{Start-Device $d front};'4'{Start-Device $d shell};'5'{Start-Device $d modes};'6'{Open-WirelessSetup $d};'7'{Quality $d};'F'{Open-FileManager $d};'P'{Open-PeripheralManager $d};'G'{Open-GamingMode $d};'N'{Open-TransportDiagnostics $d};'V'{Set-TransportPreference $d};'M'{Merge-TransportProfiles $d};'B'{return}}
        }
    }
    function Registry-Menu {
        while($true){Clear-Host;Write-Host 'SAVED DEVICE MANAGEMENT';foreach($d in $script:devices){Write-Host ('  '+$d.Name+' | USB: '+$d.USB+' | WiFi: '+$d.WiFi)}
            Write-Host '[O] Open device controls  [A] Add  [E] Edit  [D] Remove';Write-Host '[C] Connect known wireless endpoint  [B] Back'
            switch((Read-CameraMenuInput 'Select').ToUpperInvariant()){
                'O'{$d=Pick-Device;if($d){Device-Menu $d}}
                'A'{Add-Device}
                'E'{$d=Pick-Device;if($d){Edit-Device $d}}
                'D'{$d=Pick-Device;if($d -and (Read-CameraMenuInput ('Remove '+$d.Name+'? [y/N]')) -eq 'y'){$script:devices=@($script:devices | Where-Object {$_.Id -ne $d.Id});Save-Registry}}
                'C'{$ip=(Read-CameraMenuInput 'Your authorized device IP:port').Trim();if($ip -and (Safe-Wifi $ip) -and $ip.Contains(':')){& $adb connect $ip}else{Write-Host 'Invalid address.'};Pause-Menu}
                'B'{return}
            }
        }
    }
    function Scan-Network {
        $d=Pick-Device
        if($d){Open-TransportDiagnostics $d}
        else{& $adb devices -l;& $adb mdns services;Pause-Menu}
    }
    function Panel([string]$name,$target,[string]$id,[string]$transports){
        if(-not $target){return @(($name+' [OFFLINE]'),'Not connected','Connect USB or authorized WiFi.')}
        $ser=$target.Serial;if(-not $transports){$transports=$target.Transport};$lines=@($name+' ['+$transports+']');if($transports -eq 'USB + WiFi'){$lines+=('New operations: '+$target.Transport)}
        $raw=Run-Adb ('-s '+$ser+' shell dumpsys battery')
        if(-not $raw){return $lines+@('Telemetry unavailable')}
        $level=Field $raw 'level';$temp=Field $raw 'temperature';$phone=Field $raw 'PhoneTemp';$status=Field $raw 'status';$health=Field $raw 'health';$counter=Field $raw 'Charge counter';$voltage=Field $raw 'voltage';$imax=Field $raw 'Max charging current';$vmax=Field $raw 'Max charging voltage';$vin=Field $raw 'Charger voltage'
        $state=switch($status){2{'Charging'} 3{'Discharging'} 4{'Not charging'} 5{'Full'} default{'Unknown'}}
        $pct=if($null -ne $level){'{0:0}%' -f $level}else{'--'}
        $bt=if($null -ne $temp){'{0:0.0} C' -f ($temp/10)}else{'--'};$pt=if($null -ne $phone){'{0:0.0} C' -f ($phone/10)}else{'--'}
        $lines+="Battery: $pct ($state)";$lines+="Temp: $bt / Phone: $pt"
        $log=@($telemetryArchive[$id] | Where-Object {$_})
        $log+=[pscustomobject]@{Time=[datetime]::UtcNow;Battery=$level;Temp=$temp;Voltage=$voltage;Charge=$counter;Status=$status}
        $telemetryArchive[$id]=@($log | Select-Object -Last 720)
        $bv=if($voltage -gt 0){'{0:0.00} V' -f ($voltage/1000)}else{'--'};$cc=if($counter -gt 0){'{0:0} mAh' -f ($counter/1000)}else{'--'}
        $lines+="Battery: $bv / $cc"
        $power=if($imax -gt 0 -and $vmax -gt 0){'{0:0.0} W' -f ($imax*$vmax/1e12)}else{'--'};$iv=if($vin -gt 0){'{0:0.00} V' -f ($vin/1000)}else{'--'}
        $lines+="Input V: $iv / Limit: $power"
        $sys=Run-Adb ('-s '+$ser+' shell cat /sys/class/power_supply/usb/current_now') 1000
        if($sys -and $sys.Trim() -match '^\d+$'){$lines+=('USB current: {0:0} mA*' -f ([double]$sys.Trim()/1000))}else{$lines+='USB current: unavailable'}
        $trend='Net: calibrating (5 min)';$eta='ETA: collecting'
        if($counter -gt 0){
            $now=[datetime]::UtcNow;$charge=$counter/1000
            if($level -ge 99){$capacity[$id]=$charge}
            if(-not $history.ContainsKey($id)){$history[$id]=@()}
            $powerFields=[regex]::Matches($raw,'(?im)^\s*(?:AC|USB|Wireless|Dock) powered:\s*(?:true|false)\s*$')
            $source=[string]$status+'|'+(($powerFields.Value | ForEach-Object {$_.Trim().ToLowerInvariant()} | Sort-Object) -join '|')
            $samples=@($history[$id] | Where-Object {($now-$_.Time).TotalMinutes -le 15})
            if($samples.Count -gt 0 -and (($now-$samples[-1].Time).TotalMinutes -gt 3 -or $samples[-1].Source -ne $source)){$samples=@()}
            $samples+= [pscustomobject]@{Time=$now;Charge=$charge;Source=$source};$history[$id]=$samples
            if($samples.Count -ge 2){
                $hours=($now-$samples[0].Time).TotalHours;$delta=$charge-$samples[0].Charge
                if($hours -ge 5.0/60.0){
                    $rate=$delta/$hours
                    if([math]::Abs($delta) -lt 5 -or [math]::Abs($rate) -lt 25){$trend='Net: near equilibrium';$eta=if($level -ge 99){'ETA: maintaining full'}else{'ETA: no reliable trend'}}
                    elseif($rate -lt 0){$trend='Net: discharging ~{0:0} mA' -f (-$rate);$eta='To empty: ~{0:0.0} h*' -f ($charge/(-$rate))}
                    else{$trend='Net: charging ~{0:0} mA' -f $rate
                        if($level -ge 99){$eta='ETA: full'}else{
                            $full=if($capacity.ContainsKey($id)){$capacity[$id]}elseif($level -ge 20 -and $level -lt 99){$charge*100/$level}else{0}
                            if($full -gt $charge){$eta='To full: ~{0:0.0} h*' -f (($full-$charge)/$rate)}else{$eta='To full: insufficient data'}
                        }
                    }
                }
            }
        }else{$trend='Net: counter unavailable';$eta='ETA: unavailable'}
        $lines+=$trend;$lines+=$eta
        if($temp -ge 450){$lines+='WARNING: battery >= 45 C'}elseif($temp -ge 400){$lines+='CAUTION: battery >= 40 C'}elseif($null -ne $level -and $level -le 15){$lines+='CAUTION: low battery'}elseif($null -ne $health -and $health -ne 2){$lines+="CAUTION: health code $health"}elseif($null -eq $temp){$lines+='Battery temp: unavailable'}else{$lines+='No temperature/charge warning'}
        return $lines
    }
    function Box([string[]]$lines,[int]$w){
        '+'+('-'*($w-2))+'+'
        foreach($line in $lines){'| '+(Fit $line ($w-4))+' |'}
        for($i=$lines.Count;$i -lt 9;$i++){'| '+(' '*($w-4))+' |'}
        '+'+('-'*($w-2))+'+'
    }
    function Render {
        $map=Get-Connected;$used=@();$right=@()
        foreach($d in $script:devices){
            $used+=@($d.USB,$d.WiFi)
            $t=Get-Target $d $map
            $usbEvidence=$map[[string]$d.USB];$wifiEvidence=$map[[string]$d.WiFi]
            $usbMatches=$usbEvidence -and (-not $d.HardwareId -or $usbEvidence.HardwareId -ceq $d.HardwareId)
            $wifiMatches=($wifiEvidence -and (-not $d.HardwareId -or $wifiEvidence.HardwareId -ceq $d.HardwareId)) -or ($map.Values | Where-Object ProfileId -eq $d.Id)
            $available=if($usbMatches -and $wifiMatches){'USB + WiFi'}else{''}
            $right+=@(Box @(Panel $d.Name $t $d.Id $available) 42)
        }
        $unregisteredUsb=@{}
        foreach($t in ($map.Values | Sort-Object @{Expression={$_.Transport -ne 'USB'}},Serial)){
            if($used -contains $t.Serial -or $t.ProfileId){continue}
            $identity=$t.HardwareId
            if($identity -and $t.Transport -eq 'WiFi' -and $unregisteredUsb[$identity] -eq 1 -and
               @($map.Values | Where-Object {$_.Transport -eq 'WiFi' -and $_.HardwareId -ceq $identity}).Count -eq 1){continue}
            if($identity -and $t.Transport -eq 'USB'){$unregisteredUsb[$identity]++}
            $right+=@(Box @(Panel ($t.Model+' (unsaved)') $t $t.Serial '') 42)
        }
        $left=@($buildLabel,'USB preferred / adaptive quality','')
        if($script:devices.Count -eq 0){$left+='[A] Register an Android device'}
        for($index=0;$index -lt [math]::Min(2,$script:devices.Count);$index++){
            $name=Fit $script:devices[$index].Name 24
            $left+=('[{0}] Screen [{1}] Rear [{2}] Front' -f ($index+1),($index+3),($index+5))
            $left+=('    '+$name.TrimEnd())
        }
        $left+=@('', '[7] USB Connected Device','[8] List ADB devices','[0] Network discovery','[T] Terminal / ADB shell','[D] Saved device management','[R] Refresh telemetry','[C] Active Camera Sessions','[F] File Manager','[P] Peripheral Manager','[G] Gaming (PC -> Android)','[9] Exit','','* Estimates; USB current if exposed.','5-15 min rolling battery trend.','History retained while app is open.')
        Clear-Host
        $width=0
        try { $width=[Console]::WindowWidth } catch [IO.IOException] {}
        if($width -ge 82){for($i=0;$i -lt [math]::Max($left.Count,$right.Count);$i++){$l=if($i -lt $left.Count){$left[$i]}else{''};$r=if($i -lt $right.Count){$right[$i]}else{''};Write-Host ((Fit $l 40)+$r)}}else{$left | ForEach-Object {Write-Host $_};$right | ForEach-Object {Write-Host $_}}
        Write-Host ('Updated '+(Get-Date -Format 'HH:mm:ss')+' | Refresh ~5s');Write-Host 'Select: ' -NoNewline
    }
    function Terminal-Menu {
        Clear-Host
        Write-Host '[1] Host ADB Terminal  [2] Android Device Shell  [3] Connection Diagnostics  [4] Wireless Setup  [B] Back'
        switch((Read-CameraMenuInput 'Select').ToUpperInvariant()){
            '1'{
                $d=Pick-Device;$target=if($d){Get-Target $d (Get-Connected)}
                $previousPath=$env:PATH;$oldSerial=$env:ANDROID_SERIAL
                try{
                    $env:PATH=(Split-Path -Parent $adb)+';'+$env:PATH
                    $env:ANDROID_SERIAL=if($target){$target.Serial}else{''}
                    Start-Process cmd.exe -ArgumentList '/k title ADM - Host ADB Terminal'
                }finally{$env:PATH=$previousPath;$env:ANDROID_SERIAL=$oldSerial}
            }
            '2'{$d=Pick-Device;if($d){Start-Device $d shell}}
            '3'{$d=Pick-Device;if($d){Open-TransportDiagnostics $d}}
            '4'{$d=Pick-Device;if($d){Open-WirelessSetup $d}}
        }
    }
    function Usb-Menu {Clear-Host;$options=@((Get-Connected).Values | Where-Object {$_.Transport -eq 'USB'} | Sort-Object Serial);if($options.Count -eq 0){Write-Host 'No authorized USB devices';Pause-Menu;return};for($i=0;$i -lt $options.Count;$i++){Write-Host ('[{0}] {1} {2}' -f ($i+1),$options[$i].Model,$options[$i].Serial)};$n=0;if([int]::TryParse((Read-CameraMenuInput 'Select USB device'),[ref]$n) -and $n -ge 1 -and $n -le $options.Count){Start-Process $scrcpy -ArgumentList @('-s',$options[$n-1].Serial)}}
    if(Test-Path -LiteralPath $registry){$script:devices=@((ConvertFrom-Json ([IO.File]::ReadAllText($registry))) | Where-Object { $null -ne $_ });foreach($d in $script:devices){if(-not $d.Id -or -not $d.Name){throw 'Invalid adm-universal-devices.json; restore the .bak file or move the invalid registry aside.'}}}
    else{$script:devices=@()}
    & $adb start-server
    if($LASTEXITCODE -ne 0){throw 'ADB failed to start.'}
    if($script:devices.Count -eq 0){
        Write-Host 'Connect an Android phone and authorize USB debugging, or use the wireless connection menu.'
        if((Read-CameraMenuInput 'Register a connected device now? [y/N]') -eq 'y'){Add-Device}
    }
    while($true){
        Render;$until=[datetime]::UtcNow.AddSeconds(5);$key='R'
        while([datetime]::UtcNow -lt $until){Update-Cameras;if([Console]::KeyAvailable){$key=[char]::ToUpperInvariant([Console]::ReadKey($true).KeyChar);break};Start-Sleep -Milliseconds 100}
        $shortcut=[int][char]$key-48
        if($shortcut -ge 1 -and $shortcut -le 6){
            $index=($shortcut-1)%2
            if($index -lt $script:devices.Count){
                $mode=@('screen','rear','front')[[int][math]::Floor(($shortcut-1)/2)]
                Start-Device $script:devices[$index] $mode
            }
            continue
        }
        switch($key){'A'{Add-Device};'7'{Usb-Menu};'8'{& $adb devices -l;Pause-Menu};'0'{Scan-Network};'T'{Terminal-Menu};'D'{Registry-Menu};'C'{Camera-SessionsMenu};'F'{Open-FileManager};'P'{$d=Pick-Device;if($d){Open-PeripheralManager $d}};'G'{$d=Pick-Device;if($d){Open-GamingMode $d}};'9'{if(Close-ManagedCameras){exit 0}}}
    }
}catch{Write-Host ('Universal 1.2 error: '+$_.Exception.Message) -ForegroundColor Yellow;exit 1}
