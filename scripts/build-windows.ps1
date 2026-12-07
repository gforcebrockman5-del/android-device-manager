param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$stage=(New-Item -ItemType Directory -Path (Join-Path $OutputDirectory 'windows-stage')).FullName
$compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$modules=@(
    'Android_Device_Manager_Universal_1_2.bat',
    'Android_Device_Manager_Universal_Camera.ps1',
    'ADM_FileManager.ps1',
    'ADM_FileManager_Adb.ps1',
    'ADM_FileManager_Launch.ps1',
    'ADM_Peripheral_Launch.ps1',
    'ADM_Transport.ps1'
)
foreach($module in $modules){
    Copy-Item -LiteralPath (Join-Path "$root\windows" $module) -Destination $stage
}
$peripherals=(New-Item -ItemType Directory -Path (Join-Path $stage 'peripheral')).FullName
Copy-Item -LiteralPath "$root\peripheral\manager.py","$root\peripheral\input_backend.py" -Destination $peripherals
Copy-Item "$root\docs\INSTALL.md","$root\docs\PERIPHERALS.md","$root\docs\NETWORK_TRANSPORTS.md","$root\LICENSE","$root\THIRD_PARTY_NOTICES.md" $stage
$exe=Join-Path $stage 'Android Device Manager Universal.exe'
& $compiler /nologo /target:winexe "/win32icon:$root\assets\adm.ico" "/out:$exe" /reference:System.Windows.Forms.dll "$root\windows\Launcher.cs"
if($LASTEXITCODE -ne 0){throw 'Launcher compile failed'}
Compress-Archive -Path "$stage\*" -DestinationPath (Join-Path $OutputDirectory 'ADM-Universal-v1.2.0-Windows-x64.zip')
