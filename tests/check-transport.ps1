param([string]$Adb,[string]$UsbSerial,[string]$WirelessSerial)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. ([scriptblock]::Create([IO.File]::ReadAllText("$root\windows\ADM_Transport.ps1")))
$launcher=[IO.File]::ReadAllText("$root\windows\Android_Device_Manager_Universal_1_2.bat")
$marker=[regex]::Match($launcher,'(?m)^:__MANAGER_PS__\r?$')
$tokens=$null;$errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseInput($launcher.Substring($marker.Index+$marker.Length),[ref]$tokens,[ref]$errors)
if($errors){throw ($errors | Out-String)}
foreach($name in 'Get-Connected','Get-Target','Safe-Serial','Safe-Wifi'){
    $node=$ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($node.Extent.Text))
}
function Save-Registry { $script:saves++ }
if($Adb){
    function Run-Adb([string]$Arguments,[int]$Timeout=3000) {
        $raw=& $Adb ($Arguments -split ' ')
        if($LASTEXITCODE -eq 0){return $raw -join [Environment]::NewLine}
    }
}else{
    $UsbSerial='usb-demo';$WirelessSerial='192.0.2.8:5555'
    function Run-Adb([string]$Arguments,[int]$Timeout=3000) {
        switch($Arguments){
            'devices -l' {return (@('usb-demo device model:SameModel transport_id:1','192.0.2.8:5555 device model:SameModel transport_id:2','192.0.2.9:5555 device model:SameModel transport_id:3') -join [Environment]::NewLine)}
            '-s usb-demo shell getprop ro.serialno' {return 'demo-hardware'}
            '-s 192.0.2.8:5555 shell getprop ro.serialno' {return 'demo-hardware'}
            '-s 192.0.2.9:5555 shell getprop ro.serialno' {return 'other-hardware'}
            '-s usb-demo shell ip -o addr show scope global' {return (@('3: swlan0 inet 192.0.2.8/24 scope global','4: rmnet0 inet 192.0.2.17/24 scope global') -join [Environment]::NewLine)}
            default {return ''}
        }
    }
    function Get-PCAddresses {[pscustomobject]@{Interface='fixture-pc';Address=[Net.IPAddress]'192.0.2.200';Prefix=24}}
}
$script:saves=0
$d=[pscustomobject]@{Id='fixture';Name='Demo';USB=$UsbSerial;WiFi=$WirelessSerial}
$script:devices=@($d)
$map=Get-Connected
if($script:saves -ne 1 -or -not $d.HardwareId){throw 'USB identity did not persist'}
if($map[$WirelessSerial].ProfileId -ne $d.Id){throw 'Alias association incorrect'}
if((Get-Target $d $map).Serial -ne $UsbSerial){throw 'USB preference failed'}
$map.Remove($UsbSerial)
if((Get-Target $d $map).Serial -ne $WirelessSerial){throw 'Snapshot fallback failed'}
$addresses=@(Get-ReachableAndroidAddresses $UsbSerial)
if(-not $addresses.Count){throw 'Topology discovery failed'}
if(-not $Adb){
    if($addresses.Count -ne 1 -or $addresses[0].Topology -notlike 'Android-hosted hotspot*'){throw 'Hotspot detection failed'}
    $d.WiFi='192.0.2.9:5555'
    $map.Remove($WirelessSerial)
    if(Get-Target $d $map){throw 'Wrong hardware was selected'}
}
if(-not (Test-AddressPrefix ([Net.IPAddress]'fd00:1234::1') ([Net.IPAddress]'fd00:1234::81') 64)){throw 'IPv6 prefix comparison failed'}
'Topology, hardware verification, USB preference, and snapshot fallback passed.'
