# Network transport helpers. Existing sessions retain their selected transport.
$script:transportFacts=@{}
$script:standbyAttempts=@{}

function Get-HardwareIdentity([string]$Serial){
    if(-not (Safe-Serial $Serial)){return}
    $value=[string](Run-Adb "-s $Serial shell getprop ro.serialno" 1200)
    if(-not $value.Trim()){$value=[string](Run-Adb "-s $Serial shell getprop ro.boot.serialno" 1200)}
    $value=$value.Trim()
    if($value -match '^[a-zA-Z0-9][a-zA-Z0-9_.-]{3,127}$' -and $value -notmatch '^(?:unknown|undefined|null|none|0+|0123456789abcdef)$'){return $value}
}

function Get-AndroidAddresses([string]$Serial){
    $raw=[string](Run-Adb "-s $Serial shell ip -o addr show scope global" 1500)
    foreach($line in ($raw -split '\r?\n')){
        if($line -notmatch '^\d+:\s+([^ :@]+)(?:@\S+)?\s+inet6?\s+([^\s/]+)/(\d+)\b'){continue}
        $interface=$Matches[1];$hostIp=$Matches[2];$prefix=[int]$Matches[3]
        if($interface -match '^(?:lo$|rmnet|ccmni|pdp|wwan|v4-rmnet)' -or
           $line -match '\b(?:deprecated|tentative|dadfailed)\b' -or $hostIp -match '^169\.254\.'){continue}
        $ip=$null
        if([Net.IPAddress]::TryParse($hostIp,[ref]$ip) -and -not [Net.IPAddress]::IsLoopback($ip) -and -not $ip.IsIPv6LinkLocal -and -not $ip.IsIPv6Multicast){
            [pscustomobject]@{Interface=$interface;Address=$ip;Prefix=$prefix}
        }
    }
}

function Get-PCAddresses {
    foreach($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()){
        if($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback'){continue}
        foreach($entry in $nic.GetIPProperties().UnicastAddresses){
            if($entry.Address.IsIPv6LinkLocal -or [Net.IPAddress]::IsLoopback($entry.Address)){continue}
            $property=$entry.PSObject.Properties['PrefixLength']
            if($property){$prefix=$property.Value}
            elseif($entry.Address.AddressFamily -eq 'InterNetwork' -and $entry.IPv4Mask){
                $prefix=0;foreach($item in $entry.IPv4Mask.GetAddressBytes()){$prefix+=([Convert]::ToString($item,2) -replace '0').Length}
            }else{continue}
            if($prefix -gt 0){[pscustomobject]@{Interface=$nic.Name;Address=$entry.Address;Prefix=$prefix}}
        }
    }
}

function Test-AddressPrefix($A,$B,[int]$Prefix){
    $left=$A.GetAddressBytes();$right=$B.GetAddressBytes()
    if($left.Length -ne $right.Length -or $Prefix -le 0 -or $Prefix -gt 8*$left.Length){return $false}
    for($i=0;$Prefix -gt 0;$i++){
        $bits=[Math]::Min(8,$Prefix)
        $mask=256-[int][Math]::Pow(2,8-$bits)
        if(($left[$i] -band $mask) -ne ($right[$i] -band $mask)){return $false}
        $Prefix-=$bits
    }
    return $true
}

function Get-ReachableAndroidAddresses([string]$Serial){
    $pc=@(Get-PCAddresses)
    foreach($phone in (Get-AndroidAddresses $Serial)){
        $links=@($pc | Where-Object {Test-AddressPrefix $_.Address $phone.Address $_.Prefix})
        if(-not $links.Count){continue}
        $kind=switch -Regex ($phone.Interface){
            '^(ap|swlan|softap)' {'Android-hosted hotspot (inferred)';break}
            '^(rndis|usb)' {'USB tethering (inferred)';break}
            '^eth' {'Ethernet (inferred)';break}
            '^(tun|tap|wg)' {'VPN (inferred)';break}
            '^wlan' {'Shared Wi-Fi (inferred)';break}
            default {'Unknown network'}
        }
        [pscustomobject]@{Interface=$phone.Interface;Address=$phone.Address;Prefix=$phone.Prefix;PC=$links[0].Address;Topology=$kind}
    }
}

function Format-TransportAddress($Address,[int]$Port){
    if($Address.AddressFamily -eq 'InterNetworkV6'){return "[$Address]:$Port"}
    return "$($Address):$Port"
}

function Get-VerifiedAliases($Device,[hashtable]$Connected){
    $expected=$Device.HardwareId
    $usb=$Connected[[string]$Device.USB]
    if($usb -and $usb.Transport -eq 'USB' -and $usb.HardwareId){
        if($expected -and $expected -cne $usb.HardwareId){return}
        $expected=$usb.HardwareId
    }
    if(-not $expected){return}
    if(@($Connected.Values | Where-Object {$_.Transport -eq 'USB' -and $_.HardwareId -ceq $expected}).Count -gt 1){return}
    if(@($script:devices | Where-Object {$_.Id -ne $Device.Id -and $_.HardwareId -ceq $expected}).Count){return}
    $aliases=@($Connected.Values | Where-Object {$_.Transport -eq 'WiFi' -and $_.HardwareId -ceq $expected})
    if($aliases.Count -gt 1){return ($aliases | Where-Object Serial -eq $Device.WiFi)}
    $aliases
}

function Update-VerifiedStandby($Device,[hashtable]$Connected){
    if(-not $Device.HardwareId -or $Device.TransportPreference -eq 'USB' -or
       ($Connected[[string]$Device.WiFi].HardwareId -ceq $Device.HardwareId)){return}
    $known=@($Connected.Values | Where-Object ProfileId -eq $Device.Id)
    if($known.Count -eq 1 -and (Safe-Wifi $known[0].Serial)){
        $previous=$Device.WiFi;$Device.WiFi=$known[0].Serial
        try{Save-Registry}catch{$Device.WiFi=$previous}
        return
    }
    if($known.Count){return}
    $now=[datetime]::UtcNow
    if($script:standbyAttempts.ContainsKey($Device.Id) -and ($now-$script:standbyAttempts[$Device.Id]).TotalSeconds -lt 30){return}
    $script:standbyAttempts[$Device.Id]=$now
    $usb=$Connected[[string]$Device.USB]
    $target=$null
    if($usb -and $usb.HardwareId -ceq $Device.HardwareId -and $Device.WiFi -match ':(\d{1,5})$'){
        $port=[int]$Matches[1]
        $family=if($Device.WiFi.StartsWith('[')){'InterNetworkV6'}else{'InterNetwork'}
        $candidates=@(Get-ReachableAndroidAddresses $usb.Serial | Where-Object {$_.Address.AddressFamily -eq $family})
        if($candidates.Count -eq 1){
            $target=Format-TransportAddress $candidates[0].Address $port
        }
    }
    if($target -and $target -ne $Device.WiFi -and (Safe-Wifi $target) -and
       -not ($script:devices | Where-Object {$_.Id -ne $Device.Id -and $_.WiFi -eq $target})){
        [void](Run-Adb ('connect '+$target) 1500)
        if((Get-HardwareIdentity $target) -ceq $Device.HardwareId){
            $previous=$Device.WiFi;$Device.WiFi=$target
            try{Save-Registry}catch{$Device.WiFi=$previous}
            $Connected[$target]=[pscustomobject]@{Serial=$target;Model=$Device.Name;Transport='WiFi';HardwareId=$Device.HardwareId;ProfileId=$Device.Id}
            return
        }
    }
    if(-not $usb){
        $entry=Get-Target $Device $Connected -ConnectWifi
        if($entry -and $entry.HardwareId -ceq $Device.HardwareId){$Connected[$entry.Serial]=$entry}
    }
}

function Set-TransportPreference($Device){
    $value=(Read-CameraMenuInput 'Preferred transport [A] USB first [U] USB only [W] Wi-Fi only (Enter cancels)').ToUpperInvariant()
    $options=@{A='Auto';U='USB';W='WiFi'}
    if($options.ContainsKey($value)){
        $Device | Add-Member -NotePropertyName TransportPreference -NotePropertyValue $options[$value] -Force
        Save-Registry
    }
}

function Connect-KnownHardware($Device,[string]$Endpoint,[string]$Expected){
    if(-not $Expected -or -not (Safe-Wifi $Endpoint) -or -not $Endpoint.Contains(':')){return}
    $out=Run-Adb ('connect '+$Endpoint) 4500
    if($out){Write-Host $out.Trim()}
    if((Get-HardwareIdentity $Endpoint) -cne $Expected){return}
    if($script:devices | Where-Object {$_.Id -ne $Device.Id -and $_.WiFi -eq $Endpoint}){
        Write-Host 'This endpoint has another saved profile. Use Merge verified profiles to choose which settings to keep.'
        return
    }
    $oldWifi=$Device.WiFi;$oldHardware=$Device.HardwareId
    $Device.WiFi=$Endpoint
    $Device | Add-Member -NotePropertyName HardwareId -NotePropertyValue $Expected -Force
    try { Save-Registry }
    catch {$Device.WiFi=$oldWifi;$Device.HardwareId=$oldHardware;throw}
    return $true
}

function Merge-TransportProfiles($Keep){
    $other=Pick-Device
    if(-not $other -or $Keep.Id -eq $other.Id){return}
    $map=Get-Connected
    $left=$null;$right=$null
    foreach($endpoint in @($Keep.USB,$Keep.WiFi)){
        if($endpoint -and $map[$endpoint].HardwareId){$left=$map[$endpoint];break}
    }
    foreach($endpoint in @($other.USB,$other.WiFi)){
        if($endpoint -and $map[$endpoint].HardwareId){$right=$map[$endpoint];break}
    }
    if(-not $left -or -not $right -or $left.Transport -eq $right.Transport -or
       $left.HardwareId -cne $right.HardwareId -or
       ($Keep.USB -and $other.USB -and $Keep.USB -cne $other.USB)){
        Write-Host 'Connect both endpoints simultaneously. A unique verified hardware identity is required.';Pause-Menu;return
    }
    if($Keep.WiFi -and $other.WiFi -and $Keep.WiFi -ne $other.WiFi){
        Write-Host 'Both profiles have different saved Wi-Fi endpoints. Clear the unwanted one before merging.';Pause-Menu;return
    }
    if((Read-CameraMenuInput "Keep '$($Keep.Name)' and its settings, associate the endpoints, and archive '$($other.Name)' in the registry backup? [y/N]") -ne 'y'){return}
    if(Test-Path -LiteralPath $registry){
        [IO.File]::Copy($registry,($registry+'.merge-'+[guid]::NewGuid().ToString('N')+'.bak'))
    }
    $original=$script:devices;$oldUsb=$Keep.USB;$oldWifi=$Keep.WiFi;$oldIdentity=$Keep.HardwareId
    if(-not $Keep.USB){$Keep.USB=$other.USB}
    if(-not $Keep.WiFi){$Keep.WiFi=$other.WiFi}
    $Keep | Add-Member -NotePropertyName HardwareId -NotePropertyValue $left.HardwareId -Force
    $script:devices=@($script:devices | Where-Object Id -ne $other.Id)
    try {Save-Registry} catch {
        $script:devices=$original;$Keep.USB=$oldUsb;$Keep.WiFi=$oldWifi;$Keep.HardwareId=$oldIdentity
        throw
    }
}

function Open-TransportDiagnostics($Device){
    Clear-Host
    $map=Get-Connected
    $target=Get-Target $Device $map
    Write-Host "Host ADB devices and authorization:"
    & $adb devices -l
    Write-Host 'Wireless Debugging advertisements:'
    & $adb mdns services
    Write-Host 'PC interfaces:';Get-PCAddresses | Format-Table | Out-Host
    $preference=if($Device.TransportPreference){$Device.TransportPreference}else{'Auto (USB first)'}
    Write-Host "Preferred: $preference"
    if($target){
        Write-Host "Selected for new operations: $($target.Transport)"
        Write-Host "Hardware ID available: $([bool]$target.HardwareId)"
        Write-Host 'Android interfaces:';Get-AndroidAddresses $target.Serial | Format-Table | Out-Host
        $candidates=@(Get-ReachableAndroidAddresses $target.Serial)
        Write-Host 'Matching PC subnets (inference only):';$candidates | Format-Table | Out-Host
    }
    if($Device.WiFi -match '^\[?([^\]]+)\]?:(\d{1,5})$'){
        $addressText=$Matches[1];$port=[int]$Matches[2]
        if($port -gt 0 -and $port -le 65535 -and (Read-CameraMenuInput 'Probe the saved ADB TCP port? [y/N]') -eq 'y'){
            $client=New-Object Net.Sockets.TcpClient
            try {
                $task=$client.ConnectAsync($addressText,$port)
                $reachable=$task.Wait(1000) -and $client.Connected
            }catch{$reachable=$false}finally{$client.Dispose()}
            Write-Host "TCP port reachable: $reachable. An open port alone does not verify device identity."
        }
    }
    if((Read-CameraMenuInput 'Save a sanitized diagnostics summary beside the registry? [y/N]') -eq 'y'){
        $path=Join-Path (Split-Path -Parent $registry) 'adm-network-summary.txt'
        $mode=if($target){$target.Transport}else{'Offline'}
        $checked=[bool]($target -and $target.HardwareId)
        [IO.File]::WriteAllLines($path,[string[]]@("Transport: $mode","Preference: $preference","Hardware identity available: $checked","Same-subnet candidates: $(@($candidates | Where-Object {$_}).Count)"))
        Write-Host "Saved $path"
    }
    Pause-Menu
}

function Open-WirelessSetup($Device){
    $map=Get-Connected
    $usb=$map[[string]$Device.USB]
    $expected=if($usb){$usb.HardwareId}else{$Device.HardwareId}
    $mode=(Read-CameraMenuInput '[M] Connect paired Wireless Debugging [L] Configure legacy TCP/IP [S] Switch legacy ADB back to USB [B] Back').ToUpperInvariant()
    switch($mode){
        'M'{
            $advertised=[string](Run-Adb 'mdns services' 1500)
            Write-Host $advertised
            $known=@()
            if($expected){
                $pattern='(?im)^adb-'+[regex]::Escape($expected)+'-\S+\s+_adb-tls-connect\._tcp\.?\s+(\S+)'
                $known=@([regex]::Matches($advertised,$pattern))
            }
            if($known.Count -eq 1){
                $candidate=$known[0].Groups[1].Value
                if((Read-CameraMenuInput "Try the advertised Wireless Debugging endpoint $candidate? [y/N]") -eq 'y'){
                    if(Connect-KnownHardware $Device $candidate $expected){Write-Host 'Verified matching device. Wireless transport saved.';break}
                    Write-Host 'The advertisement could not be verified. Check pairing and connectivity.'
                }
            }
            $endpoint=(Read-CameraMenuInput 'Enter the already paired connection address:port (Enter cancels)').Trim()
            if($endpoint -and (Connect-KnownHardware $Device $endpoint $expected)){Write-Host 'Verified matching device. Wireless transport saved.'}
            elseif($endpoint){Write-Host 'Cannot verify the endpoint. Pair on the PC with adb pair, or connect USB to establish identity.'}
        }
        'L'{
            if(-not $usb -or -not $expected){Write-Host 'Connect an authorized USB transport with a readable hardware identity first.';break}
            $candidates=@(Get-ReachableAndroidAddresses $usb.Serial | Where-Object {$_.Address.AddressFamily -eq 'InterNetwork'})
            if(-not $candidates.Count){Write-Host 'No Android IPv4 address matches an active PC subnet.';break}
            for($i=0;$i -lt $candidates.Count;$i++){Write-Host "[$($i+1)] $($candidates[$i].Address) $($candidates[$i].Topology)"}
            $index=0
            if(-not [int]::TryParse((Read-CameraMenuInput 'Choose Android address (Enter cancels)'),[ref]$index) -or $index -lt 1 -or $index -gt $candidates.Count){break}
            if((Read-CameraMenuInput 'Legacy ADB authenticates but does not encrypt transport. Use only on a trusted network. Restarting adbd may interrupt active sessions. Type ENABLE to proceed') -cne 'ENABLE'){break}
            $endpoint=Format-TransportAddress $candidates[$index-1].Address 5555
            $result=Run-Adb "-s $($usb.Serial) tcpip 5555" 6000
            if(-not $result){Write-Host 'The phone did not confirm legacy TCP/IP mode.';break}
            Start-Sleep -Milliseconds 900
            if(Connect-KnownHardware $Device $endpoint $expected){Write-Host 'Wireless ADB and hardware identity verified. You can now remove USB.'}
            else{Write-Host 'Wireless connection could not be verified. The saved profile was preserved. Legacy ADB may still be listening; use USB to recover or switch back.'}
        }
        'S'{
            if(-not $Device.WiFi -or $Device.WiFi -notmatch ':5555$' -or -not $expected -or (Get-HardwareIdentity $Device.WiFi) -cne $expected){
                Write-Host 'No verified legacy wireless endpoint is available.';break
            }
            if((Read-CameraMenuInput 'Switch adbd to USB mode? This terminates wireless sessions. Type USB to confirm') -ceq 'USB'){
                $result=Run-Adb "-s $($Device.WiFi) usb" 5000
                if($result){Write-Host $result.Trim()}else{Write-Host 'The mode change could not be confirmed. Check the phone and ADB connection.'}
            }
        }
    }
    Pause-Menu
}
