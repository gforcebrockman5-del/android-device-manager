# Loaded by the Universal 1.0 batch in its Windows PowerShell STA process.
Add-Type -AssemblyName System.Windows.Forms,System.Drawing

function New-CameraNativeType {
    $name=New-Object Reflection.AssemblyName('AndroidDeviceManager.Windows')
    $assembly=[AppDomain]::CurrentDomain.DefineDynamicAssembly($name,[Reflection.Emit.AssemblyBuilderAccess]::Run)
    $module=$assembly.DefineDynamicModule($name.Name)
    $type=$module.DefineType('AdmCameraNative',[Reflection.TypeAttributes]'Public, Abstract, Sealed')
    $definitions=@(
        @('GetWindowThreadProcessId',[uint32],[type[]]@([IntPtr],[uint32].MakeByRefType())),
        @('PostMessageW',[bool],[type[]]@([IntPtr],[uint32],[IntPtr],[IntPtr])),
        @('MapVirtualKeyW',[uint32],[type[]]@([uint32],[uint32])),
        @('GetWindowRect',[bool],[type[]]@([IntPtr],[IntPtr]))
    )
    foreach($definition in $definitions){
        $method=$type.DefinePInvokeMethod($definition[0],'user32.dll',
            [Reflection.MethodAttributes]'Public, Static, PinvokeImpl',[Reflection.CallingConventions]::Standard,
            $definition[1],$definition[2],[Runtime.InteropServices.CallingConvention]::Winapi,
            [Runtime.InteropServices.CharSet]::Unicode)
        $method.SetImplementationFlags($method.GetMethodImplementationFlags() -bor [Reflection.MethodImplAttributes]::PreserveSig)
    }
    [void]$type.CreateType()
}
if(-not ('AdmCameraNative' -as [type])){New-CameraNativeType}

function Test-CameraWindowOwner([IntPtr]$Window,[int]$ProcessId) {
    [uint32]$owner=0
    $Window -ne [IntPtr]::Zero -and [AdmCameraNative]::GetWindowThreadProcessId($Window,[ref]$owner) -ne 0 -and $owner -eq $ProcessId
}

function Get-CameraWindowRect([IntPtr]$Window) {
    $buffer=[Runtime.InteropServices.Marshal]::AllocHGlobal(16)
    try {
        if([AdmCameraNative]::GetWindowRect($Window,$buffer)){
            [pscustomobject]@{
                Left=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,0)
                Top=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,4)
                Right=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,8)
                Bottom=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,12)
            }
        }
    }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($buffer)}
}

function New-CameraKeyExpression($Window,[int]$Key,[bool]$Up,[bool]$Extended) {
    $scan=[AdmCameraNative]::MapVirtualKeyW($Key,0) -band 255
    $flags=1+($scan -shl 16)
    if($Extended){$flags=$flags -bor 0x01000000}
    if($Up){$flags=$flags -bor 0xc0000000}
    $message=if($Up){0x101}else{0x100}
    $expressions=[Linq.Expressions.Expression[]]@(
        $Window
        [Linq.Expressions.Expression]::Constant([uint32]$message)
        [Linq.Expressions.Expression]::Constant([IntPtr]$Key)
        [Linq.Expressions.Expression]::Constant([IntPtr][long]$flags)
    )
    [Linq.Expressions.Expression]::Call([AdmCameraNative].GetMethod('PostMessageW'),$expressions)
}

$script:cameraKeyBatches=@{}
function Send-CameraShortcut([IntPtr]$Window,[int]$ProcessId,$Key) {
    if(-not (Test-CameraWindowOwner $Window $ProcessId)){return $false}
    $name=$Key -join ':'
    if(-not $script:cameraKeyBatches.ContainsKey($name)){
        # Queue a chord in native-call order without a PowerShell call between messages.
        $handle=[Linq.Expressions.Expression]::Parameter([IntPtr],'window')
        $arrow=$Key[0] -ge 0x25 -and $Key[0] -le 0x28
        $calls=@(
            if($Key[2]){New-CameraKeyExpression $handle 0x11 $false $true}
            if($Key[1]){New-CameraKeyExpression $handle 0x10 $false $false}
            New-CameraKeyExpression $handle $Key[0] $false $arrow
            New-CameraKeyExpression $handle $Key[0] $true $arrow
            if($Key[1]){New-CameraKeyExpression $handle 0x10 $true $false}
            if($Key[2]){New-CameraKeyExpression $handle 0x11 $true $true}
        )
        $chord=$calls[0]
        for($index=1;$index -lt $calls.Count;$index++){
            $chord=[Linq.Expressions.Expression]::And($chord,$calls[$index])
        }
        $script:cameraKeyBatches[$name]=[Linq.Expressions.Expression]::Lambda($chord,[Linq.Expressions.ParameterExpression[]]@($handle)).Compile()
    }
    $script:cameraKeyBatches[$name].DynamicInvoke([object[]]@($Window))
}

function Quote-CameraArgument([string]$Value) {
    '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

$script:cameraSessions=@{}
$script:cameraModes=@{}
$script:cameraTelemetry=@{}
$script:cameraTick=[datetime]::MinValue
$script:pumpingCameras=$false
$script:fillPackage='local.adm.screenfill'
$script:cameraActions=@{
    'Zoom +'=@(38,$false,$true); 'Zoom -'=@(40,$false,$true)
    'Torch on'=@(84,$false,$true); 'Torch off'=@(84,$true,$true)
    'Rotate right'=@(39,$false,$true); 'Rotate left'=@(37,$false,$true)
    'Reset video'=@(82,$true,$true); 'Fullscreen'=@(122,$false,$false)
}
$script:cameraPresets=[ordered]@{
    Studio=@('3840x2160',30,'40M'); Gaming=@('1920x1080',60,'20M')
    Cinematic=@('3840x2160',24,'40M'); Discord=@('1920x1080',30,'8M')
    'Low Power'=@('1280x720',30,'5M'); Adaptive=@('',30,'')
}

function Read-CameraMenuInput([string]$Prompt) {
    Write-Host "${Prompt}: " -NoNewline
    $value=New-Object Text.StringBuilder
    while($true){
        Update-Cameras
        if(-not [Console]::KeyAvailable){Start-Sleep -Milliseconds 40;continue}
        $key=[Console]::ReadKey($true)
        if($key.Key -eq 'Enter'){Write-Host;return $value.ToString()}
        if($key.Key -eq 'Backspace' -and $value.Length){
            $value.Length--
            [Console]::Write("`b `b")
        }elseif(-not [char]::IsControl($key.KeyChar)){
            [void]$value.Append($key.KeyChar)
            [Console]::Write($key.KeyChar)
        }
    }
}

function Get-CameraSetting($Device,[string]$Facing) {
    $saved=$Device.CameraDefaults
    $profile=$null
    if($saved){$profile=$saved.PSObject.Properties[$Facing].Value}
    if($profile){return ($profile | ConvertTo-Json -Depth 6 | ConvertFrom-Json)}
    [pscustomobject]@{
        Lens='Auto'; Resolution=if($Facing -eq 'front'){$Device.FrontRes}else{$Device.UsbRes}
        Fps=$Device.Fps; Rate=if($Facing -eq 'front'){$Device.UsbFrontRate}else{$Device.UsbRate}
        Codec='h264'; Orientation='0'; Connection='Auto'; Adaptive=$true
    }
}

function Get-CameraTarget($Device,[string]$Connection) {
    $connected=Get-Connected
    if($Connection -eq 'USB'){
        if($Device.USB){return $connected[[string]$Device.USB]}
        return
    }
    if($Connection -eq 'WiFi'){
        return Get-Target ([pscustomobject]@{USB='';WiFi=$Device.WiFi;Name=$Device.Name}) $connected -ConnectWifi
    }
    Get-Target $Device $connected -ConnectWifi
}

function Get-CameraEffective($Device,[string]$Facing,$Setting,$Target) {
    $resolution=$Setting.Resolution
    $rate=$Setting.Rate
    if($Setting.Adaptive){
        if($Facing -eq 'front'){
            $resolution=$Device.FrontRes
            $rate=if($Target.Transport -eq 'USB'){$Device.UsbFrontRate}else{$Device.WifiFrontRate}
        }else{
            $resolution=if($Target.Transport -eq 'USB'){$Device.UsbRes}else{$Device.WifiRes}
            $rate=if($Target.Transport -eq 'USB'){$Device.UsbRate}else{$Device.WifiRate}
        }
    }
    if($resolution -notmatch '^[1-9]\d{1,4}x[1-9]\d{1,4}$' -or $rate -notmatch '^[1-9]\d{0,2}M$' -or
       [string]$Setting.Fps -notmatch '^[1-9]\d{0,2}$' -or $Setting.Codec -notin 'h264','h265' -or
       $Setting.Orientation -notin '0','90','180','270' -or $Setting.Connection -notin 'Auto','USB','WiFi' -or
       ($Setting.Lens -ne 'Auto' -and $Setting.Lens -notmatch '^[A-Za-z0-9_.-]+$')){
        throw 'Invalid camera settings. Use a size such as 1920x1080 and a bitrate such as 20M.'
    }
    [pscustomobject]@{Resolution=$resolution;Rate=$rate;Fps=[int]$Setting.Fps}
}

function Start-CameraChild([string[]]$Arguments) {
    $line=($Arguments | ForEach-Object {Quote-CameraArgument $_}) -join ' '
    $prefix=Join-Path ([IO.Path]::GetTempPath()) ('adm-scrcpy-'+[guid]::NewGuid().ToString('N'))
    $paths=@($prefix+'.out.log';$prefix+'.err.log')
    $env:ADB=$adb
    try{
        $process=Start-Process -FilePath $scrcpy -ArgumentList $line -WorkingDirectory (Split-Path -Parent $scrcpy) -PassThru -WindowStyle Hidden -RedirectStandardOutput $paths[0] -RedirectStandardError $paths[1]
        $streams=@(foreach($path in $paths){
            $stream=[IO.File]::Open($path,'Open','Read','ReadWrite')
            [pscustomobject]@{Reader=(New-Object IO.StreamReader($stream));Tail=''}
        })
        [pscustomobject]@{Process=$process;Paths=$paths;Streams=$streams}
    }catch{
        if($process -and -not $process.HasExited){[void]$process.CloseMainWindow()}
        foreach($path in $paths){if([IO.File]::Exists($path)){try{[IO.File]::Delete($path)}catch [IO.IOException]{}}}
        throw
    }
}

function Read-CameraChild($Child) {
    foreach($stream in $Child.Streams){
        $text=$stream.Tail+$stream.Reader.ReadToEnd()
        # Split on LF and trim optional CR, retaining a partial final line.
        $lines=$text.Split("`n")
        $stream.Tail=$lines[-1]
        for($index=0;$index -lt $lines.Length-1;$index++){$lines[$index].TrimEnd("`r")}
    }
}

function Remove-CameraChild($Child) {
    foreach($stream in $Child.Streams){$stream.Reader.Dispose()}
    $Child.Process.Dispose()
    foreach($path in $Child.Paths){if([IO.File]::Exists($path)){try{[IO.File]::Delete($path)}catch [IO.IOException]{}}}
}

function Get-CameraModes($Target) {
    if($script:cameraModes.ContainsKey($Target.Serial)){return $script:cameraModes[$Target.Serial]}
    $child=Start-CameraChild @('-s',$Target.Serial,'--list-camera-sizes')
    try {
        if(-not $child.Process.WaitForExit(6500)){
            $child.Process.Kill()
            throw 'The phone did not return its camera modes in time.'
        }
        $child.Process.WaitForExit()
        $mode=$null
        $modes=@(foreach($line in (Read-CameraChild $child)){
            if($line -match '^\s*--camera-id=(\S+)\s+\((back|front|external),.*?fps=\{([^}]*)\}'){
                $mode=[pscustomobject]@{Id=$Matches[1];Facing=$Matches[2];Fps=@($Matches[3] -split '\s*,\s*');Sizes=@()}
                $mode
            }elseif($mode -and $line -match '^\s*-\s+(\d+x\d+)\b'){
                $mode.Sizes+=@($Matches[1])
            }
        })
        if(-not $modes.Count){throw 'scrcpy did not return a usable camera mode list.'}
        $script:cameraModes[$Target.Serial]=$modes
        $modes
    }finally{Remove-CameraChild $child}
}

function Test-CameraMode($Target,[string]$Facing,$Setting,$Effective) {
    $modes=@(Get-CameraModes $Target | Where-Object Facing -eq $Facing)
    if($Setting.Lens -eq 'Auto'){$modes=@($modes | Select-Object -First 1)}
    else{$modes=@($modes | Where-Object Id -eq $Setting.Lens)}
    if(-not ($modes | Where-Object {$_.Sizes -contains $Effective.Resolution -and $_.Fps -contains [string]$Effective.Fps})){
        throw "This lens does not advertise $($Effective.Resolution) and $($Effective.Fps) FPS. Check Camera modes."
    }
}

function Get-CameraWindow($Session) {
    if(-not $Session.Child -or $Session.Child.Process.HasExited){return [IntPtr]::Zero}
    $p=$Session.Child.Process
    $p.Refresh()
    $p.MainWindowHandle
}

function Start-CameraFeed($Session,$Target,$Setting,$Effective,[string]$Recording) {
    $arguments=@('-s',$Target.Serial,'--video-source=camera',("--video-codec="+$Setting.Codec),'--no-audio',
        '--window-width=960','--window-height=540','--print-fps','--shortcut-mod=lalt,lsuper,rctrl',
        "--camera-size=$($Effective.Resolution)","--camera-fps=$($Effective.Fps)","--video-bit-rate=$($Effective.Rate)",
        "--capture-orientation=$($Setting.Orientation)","--window-title=$($Session.Title)",'--verbosity=debug')
    if($Setting.Lens -eq 'Auto'){$arguments+="--camera-facing=$($Session.Facing)"}
    else{$arguments+="--camera-id=$($Setting.Lens)"}
    if($Recording){$arguments+=@('--record-format=mkv',"--record=$Recording")}
    $Session.Child=Start-CameraChild $arguments
    $Session.Target=$Target
    $Session.Setting=$Setting
    $Session.Effective=$Effective
    $Session.Recording=$Recording
    $Session.RecordStarted=$null
    $Session.Started=[datetime]::UtcNow
    $Session.Actual='N/A'
    $Session.Fps='N/A'
    $Session.Skipped='N/A'
    $Session.FpsAt=[datetime]::MinValue
    $Session.Encoder='N/A'
    $Session.CameraId='N/A'
    $Session.Warning=''
    $Session.ControlFeedback=''
    $Session.PendingControl=$null
    $Session.Ended=$false
    $Session.Place=($null -eq $Session.Form -or $Session.Form.IsDisposed)
}

function Stop-CameraFeed($Session) {
    if(-not $Session.Child){return $true}
    $p=$Session.Child.Process
    if($p.HasExited){return $true}
    $deadline=[datetime]::UtcNow.AddSeconds(5)
    do{
        $window=Get-CameraWindow $Session
        if((Test-CameraWindowOwner $window $p.Id) -and [AdmCameraNative]::PostMessageW($window,0x10,[IntPtr]::Zero,[IntPtr]::Zero)){return $p.WaitForExit(8000)}
        if($p.HasExited){return $true}
        Start-Sleep -Milliseconds 75
    }while([datetime]::UtcNow -lt $deadline)
    return $false
}

function Dispose-CameraChild($Session) {
    if($Session.Child -and $Session.Child.Process.HasExited){
        $Session.Child.Process.WaitForExit()
        Read-CameraLog $Session
        if($Session.FillOn){
            try { Set-CameraFillLight $Session $false }
            catch { $Session.Warning='Could not reach the phone to turn off its fill light. Tap the white phone display to close it.' }
        }
        Remove-CameraChild $Session.Child
        $Session.Child=$null
    }
}

function Read-CameraLog($Session) {
    if(-not $Session.Child){return}
    foreach($line in (Read-CameraChild $Session.Child)){
        if($line -match '\bTexture(?: \([^)]*\))?:\s*(\d+x\d+)'){$Session.Actual=$Matches[1]}
        if($line -match '\bUsing camera ''([^'']+)'''){$Session.CameraId=$Matches[1]}
        if($line -match '(?:Using (?:video )?encoder|Video encoder)[: ]+[''"]?([^''"]+)'){$Session.Encoder=$Matches[1]}
        if($line -match '^INFO: (\d+(?:\.\d+)?)\s+fps(?:\s+\(\+(\d+)\s+frames? skipped\))?$'){
            $Session.Fps=$Matches[1]
            $Session.Skipped=if($Matches[2]){$Matches[2]}else{'0'}
            $Session.FpsAt=[datetime]::UtcNow
        }
        if($line -match 'Recording started'){$Session.RecordStarted=[datetime]::UtcNow}
        if($line -match 'Recording complete'){$Session.LastRecording=$Session.Recording}
        if($Session.PendingControl -and $line -match $Session.PendingControl.Pattern){
            $Session.ControlFeedback="$($Session.PendingControl.Name) confirmed by scrcpy"
            $Session.PendingControl=$null
        }
        if($line -match '\b(?:WARN|ERROR):'){$Session.Warning=$line}
    }
}

function Save-CameraSetting($Session,$Setting,[string]$Folder) {
    $device=$Session.Device
    if($script:devices -notcontains $device){throw 'This device was removed from the saved registry.'}
    $old=$device.PSObject.Properties['CameraDefaults']
    $previous=if($old){$old.Value}else{$null}
    $defaults=if($previous){$previous | ConvertTo-Json -Depth 6 | ConvertFrom-Json}else{[pscustomobject]@{}}
    $defaults | Add-Member NoteProperty $Session.Facing $Setting -Force
    if($Folder){$defaults | Add-Member NoteProperty RecordingFolder $Folder -Force}
    $device | Add-Member NoteProperty CameraDefaults $defaults -Force
    try { Save-Registry }
    catch {
        if($old){$device.CameraDefaults=$previous}else{$device.PSObject.Properties.Remove('CameraDefaults')}
        throw
    }
}

function Restart-CameraFeed($Session,$Target,$Setting,$Effective,[string]$Recording) {
    $previousTarget=$Session.Target
    $previousSetting=$Session.Setting
    $previousEffective=$Session.Effective
    $wasRunning=$Session.Child -and -not $Session.Child.Process.HasExited
    if(-not (Stop-CameraFeed $Session)){throw 'scrcpy did not close. Close its camera window and retry. Recording may still be active.'}
    Dispose-CameraChild $Session
    try{
        Start-CameraFeed $Session $Target $Setting $Effective $Recording
        $deadline=[datetime]::UtcNow.AddSeconds(9)
        do{
            Read-CameraLog $Session
            if($Session.Child.Process.HasExited){break}
            if($Session.Actual -ne 'N/A' -and (-not $Recording -or $Session.RecordStarted)){return}
            Start-Sleep -Milliseconds 90
        }while([datetime]::UtcNow -lt $deadline)
        throw 'The replacement camera did not produce video.'
    }catch{
        $reason=($_.Exception.Message,$Session.Warning -join ' ').Trim()
        if(Stop-CameraFeed $Session){
            Dispose-CameraChild $Session
            if($wasRunning){
                Start-CameraFeed $Session $previousTarget $previousSetting $previousEffective ''
                throw "$reason Reopening the previous preview."
            }
            $Session.Ended=$true
            $Session.Recording=''
        }
        throw $reason
    }
}

function Confirm-Camera([string]$Text,$Form=$null) {
    $buttons=[Windows.Forms.MessageBoxButtons]::YesNo
    $icon=[Windows.Forms.MessageBoxIcon]::Warning
    $default=[Windows.Forms.MessageBoxDefaultButton]::Button2
    if($Form){return [Windows.Forms.MessageBox]::Show($Form,$Text,'Camera session',$buttons,$icon,$default) -eq 'Yes'}
    return [Windows.Forms.MessageBox]::Show($Text,'Camera session',$buttons,$icon,$default) -eq 'Yes'
}

function Open-ManagedCamera($Device,[string]$Facing) {
    $key=$Device.Id+'/'+$Facing
    $existing=$script:cameraSessions[$key]
    if($existing -and -not $existing.Ended -and $existing.Child -and -not $existing.Child.Process.HasExited){
        Show-CameraPanel $existing
        return
    }
    $other=$script:cameraSessions.Values | Where-Object {
        $_.Device.Id -eq $Device.Id -and $_.Facing -ne $Facing -and $_.Child -and -not $_.Child.Process.HasExited
    }
    if($other -and (Read-CameraMenuInput 'Opening a second camera on this phone may interrupt the first. Continue? [y/N]') -ne 'y'){return}
    $setting=Get-CameraSetting $Device $Facing
    $target=Get-CameraTarget $Device $setting.Connection
    if(-not $target){throw 'The requested camera connection is unavailable.'}
    $effective=Get-CameraEffective $Device $Facing $setting $target
    $title=if($Facing -eq 'front'){$Device.FrontTitle}else{$Device.RearTitle}
    if([string]::IsNullOrWhiteSpace($title)){throw 'The configured camera window title is missing.'}
    if($existing){
        Dispose-CameraChild $existing
        if($existing.Form -and -not $existing.Form.IsDisposed){$existing.Form.Close()}
    }
    $session=[pscustomobject]@{
        Key=$key;Device=$Device;Facing=$Facing;Title=$title;Form=$null;Child=$null
        Target=$null;Setting=$null;Effective=$null;Recording='';RecordStarted=$null;Started=$null
        Actual='N/A';Fps='N/A';Skipped='N/A';FpsAt=[datetime]::MinValue;Encoder='N/A';CameraId='N/A'
        Warning='';Ended=$false;Place=$true;Controls=$null;LastRecording='';ExitCode=$null;Busy=$false;Folder=''
        ControlFeedback='';PendingControl=$null;FillOn=$false;FillChecked=[datetime]::MinValue
    }
    Start-CameraFeed $session $target $setting $effective ''
    $script:cameraSessions[$key]=$session
    Show-CameraPanel $session
}

function Add-PanelButton($Row,[string]$Text,[string]$Action) {
    $button=New-Object Windows.Forms.Button
    $button.Text=$Text
    $button.UseMnemonic=$false
    $button.AutoSize=$true
    $button.FlatStyle='Flat'
    $button.BackColor=[Drawing.Color]::FromArgb(39,49,61)
    $button.Tag=$Action
    $button.Add_Click({param($sender,$eventArgs) Invoke-CameraPanelAction $sender.FindForm().Tag $sender.Tag})
    [void]$Row.Controls.Add($button)
    $button
}

function Add-PanelRow($Layout,[string]$Label) {
    $row=New-Object Windows.Forms.FlowLayoutPanel
    $row.Dock='Fill'
    $row.AutoSize=$true
    $row.WrapContents=$true
    $row.Margin=New-Object Windows.Forms.Padding(0,2,0,2)
    if($Label){
        $caption=New-Object Windows.Forms.Label
        $caption.Text=$Label
        $caption.Width=104
        $caption.Height=25
        $caption.TextAlign='MiddleLeft'
        [void]$row.Controls.Add($caption)
    }
    [void]$Layout.Controls.Add($row)
    $row
}

function Add-PanelChoice($Row,[string[]]$Choices,[string]$Value,[int]$Width,[switch]$Editable) {
    $box=New-Object Windows.Forms.ComboBox
    $box.Width=$Width
    $box.BackColor=[Drawing.Color]::FromArgb(44,53,64)
    $box.ForeColor=[Drawing.Color]::WhiteSmoke
    $box.DropDownStyle=if($Editable){'DropDown'}else{'DropDownList'}
    if($Choices.Count){$box.Items.AddRange([object[]]$Choices)}
    if($Editable){$box.Text=$Value}else{$box.SelectedItem=$Value}
    [void]$Row.Controls.Add($box)
    $box
}

function Add-PanelText($Layout,[int]$Height) {
    $label=New-Object Windows.Forms.Label
    $label.Dock='Fill'
    $label.Height=$Height
    $label.Padding=New-Object Windows.Forms.Padding(6,4,4,4)
    $label.BackColor=[Drawing.Color]::FromArgb(34,42,52)
    [void]$Layout.Controls.Add($label)
    $label
}

function Show-CameraPanel($Session) {
    if($Session.Form -and -not $Session.Form.IsDisposed){
        $Session.Form.WindowState='Normal'
        $Session.Form.Activate()
        return
    }
    $form=New-Object Windows.Forms.Form
    $form.Text="Camera Controls - $($Session.Title)"
    $form.Tag=$Session
    $form.Font=New-Object Drawing.Font('Segoe UI',9)
    $form.BackColor=[Drawing.Color]::FromArgb(23,30,39)
    $form.ForeColor=[Drawing.Color]::FromArgb(229,236,243)
    $form.ClientSize=New-Object Drawing.Size(490,655)
    $form.MinimumSize=New-Object Drawing.Size(420,420)
    $form.StartPosition='Manual'
    $form.Location=[Windows.Forms.Cursor]::Position
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'
    $layout.AutoScroll=$true
    $layout.ColumnCount=1
    $layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100))) | Out-Null
    $layout.Padding=New-Object Windows.Forms.Padding(10)
    [void]$form.Controls.Add($layout)
    $controls=@{}
    $controls.Header=Add-PanelText $layout 28
    $controls.Stats=Add-PanelText $layout 80
    $controls.Battery=Add-PanelText $layout 78
    $controls.Status=Add-PanelText $layout 45
    $row=Add-PanelRow $layout
    $controls.Live=@(foreach($action in 'Zoom +','Zoom -','Torch on','Torch off','Rotate left','Rotate right','Reset video','Fullscreen'){
        Add-PanelButton $row $action $action
    })
    if($Session.Facing -eq 'front'){
        $controls.Live | Where-Object Text -like 'Torch*' | ForEach-Object {$_.Visible=$false}
        $controls.Fill=Add-PanelButton $row 'Screen fill light on' 'Screen fill'
    }
    $row=Add-PanelRow $layout
    $top=New-Object Windows.Forms.CheckBox
    $top.Text='Always on top'
    $top.AutoSize=$true
    $top.Add_CheckedChanged({param($sender,$eventArgs) $sender.FindForm().TopMost=$sender.Checked})
    [void]$row.Controls.Add($top)
    $unsupported=New-Object Windows.Forms.Label
    $unsupported.Text='Torch brightness / display power: N/A'
    $unsupported.AutoSize=$true
    $unsupported.Padding=New-Object Windows.Forms.Padding(5,4,0,0)
    [void]$row.Controls.Add($unsupported)
    $setting=$Session.Setting
    $row=Add-PanelRow $layout 'Preset'
    $controls.Preset=Add-PanelChoice $row (@('Custom')+@($script:cameraPresets.Keys)) 'Custom' 125
    $controls.Preset.Add_SelectionChangeCommitted({param($sender,$eventArgs) Invoke-CameraPanelAction $sender.FindForm().Tag 'Preset'})
    $row=Add-PanelRow $layout 'Lens'
    $controls.Lens=Add-PanelChoice $row @('Auto') $setting.Lens 104 -Editable
    [void](Add-PanelButton $row 'Camera modes' 'Modes')
    $row=Add-PanelRow $layout 'Size / FPS / Mbps'
    $controls.Resolution=Add-PanelChoice $row @('3840x2160','1920x1080','1280x720') $setting.Resolution 105 -Editable
    $controls.Fps=Add-PanelChoice $row @('24','30','60') ([string]$setting.Fps) 55 -Editable
    $controls.Rate=Add-PanelChoice $row @('5M','8M','20M','40M') $setting.Rate 60 -Editable
    $row=Add-PanelRow $layout 'Codec / rotation'
    $controls.Codec=Add-PanelChoice $row @('h264','h265') $setting.Codec 85
    $controls.Orientation=Add-PanelChoice $row @('0','90','180','270') $setting.Orientation 65
    $row=Add-PanelRow $layout 'Connection'
    $controls.Connection=Add-PanelChoice $row @('Auto','USB','WiFi') $setting.Connection 85
    $controls.Adaptive=New-Object Windows.Forms.CheckBox
    $controls.Adaptive.Text='Adaptive quality'
    $controls.Adaptive.AutoSize=$true
    $controls.Adaptive.Checked=$setting.Adaptive
    $controls.Adaptive.Add_CheckedChanged({param($sender,$eventArgs) Set-AdaptiveFields $sender.FindForm().Tag})
    [void]$row.Controls.Add($controls.Adaptive)
    $row=Add-PanelRow $layout
    $controls.Apply=Add-PanelButton $row 'Apply' 'Apply'
    $controls.Save=Add-PanelButton $row 'Apply & save default' 'Save'
    $row=Add-PanelRow $layout 'MKV destination'
    $controls.Folder=New-Object Windows.Forms.TextBox
    $controls.Folder.Width=230
    $controls.Folder.BackColor=[Drawing.Color]::FromArgb(44,53,64)
    $controls.Folder.ForeColor=[Drawing.Color]::WhiteSmoke
    $controls.Folder.Text=if($Session.Folder){$Session.Folder}elseif($Session.Device.CameraDefaults.RecordingFolder){$Session.Device.CameraDefaults.RecordingFolder}else{Join-Path ([Environment]::GetFolderPath('MyVideos')) 'Android Device Manager'}
    [void]$row.Controls.Add($controls.Folder)
    [void](Add-PanelButton $row 'Browse' 'Browse')
    $row=Add-PanelRow $layout
    $controls.Record=Add-PanelButton $row 'Start recording' 'Record'
    $controls.Restart=Add-PanelButton $row 'Restart camera' 'Restart'
    $controls.Stop=Add-PanelButton $row 'Stop camera' 'Stop'
    $Session.Controls=$controls
    $Session.Form=$form
    $Session.Place=$true
    Set-AdaptiveFields $Session
    Update-CameraPanel $Session
    $form.Show()
}

function Set-AdaptiveFields($Session) {
    $c=$Session.Controls
    $c.Resolution.Enabled=-not $c.Adaptive.Checked
    $c.Rate.Enabled=-not $c.Adaptive.Checked
}

function Set-CameraPreset($Session) {
    $c=$Session.Controls
    $preset=$script:cameraPresets[$c.Preset.Text]
    if(-not $preset){return}
    $c.Adaptive.Checked=$c.Preset.Text -eq 'Adaptive'
    if(-not $c.Adaptive.Checked){
        $c.Resolution.Text=$preset[0]
        $c.Rate.Text=$preset[2]
    }
    $c.Fps.Text=[string]$preset[1]
}

function Get-CameraPanelSettings($Session) {
    $c=$Session.Controls
    [pscustomobject]@{
        Lens=$c.Lens.Text.Trim(); Resolution=$c.Resolution.Text.Trim(); Fps=$c.Fps.Text.Trim()
        Rate=$c.Rate.Text.Trim(); Codec=$c.Codec.Text; Orientation=$c.Orientation.Text
        Connection=$c.Connection.Text; Adaptive=$c.Adaptive.Checked
    }
}

function Get-RecordingPath($Session) {
    $folder=$Session.Controls.Folder.Text.Trim()
    if(-not [IO.Path]::IsPathRooted($folder)){throw 'Choose a full recording destination path.'}
    $folder=[IO.Path]::GetFullPath($folder)
    [void][IO.Directory]::CreateDirectory($folder)
    $name=$Session.Device.Name
    foreach($bad in [IO.Path]::GetInvalidFileNameChars()){$name=$name.Replace($bad,'_')}
    $stamp=Get-Date -Format 'yyyy-MM-dd_HH-mm-ss_fff'
    $path=Join-Path $folder "$name-$($Session.Facing)-$stamp.mkv"
    if(Test-Path -LiteralPath $path){throw 'A recording already exists with this filename. Try again.'}
    $Session.Folder=$folder
    $path
}

function Invoke-CameraShortcut($Session,[string]$Action) {
    $key=$script:cameraActions[$Action]
    $window=Get-CameraWindow $Session
    $expected=switch($Action){
        'Torch on' {'Turn camera torch on'}
        'Torch off' {'Turn camera torch off'}
        'Reset video' {'Video capture reset'}
    }
    Read-CameraLog $Session
    if(-not $key -or -not $Session.Child -or -not (Send-CameraShortcut $window $Session.Child.Process.Id $key)){
        throw 'The camera window is unavailable.'
    }
    if($expected){
        $Session.ControlFeedback="$Action requested"
        $Session.PendingControl=@{Name=$Action;Pattern=$expected;Until=[datetime]::UtcNow.AddSeconds(3)}
    }
}

function Set-CameraFillLight($Session,[bool]$Enable) {
    $serial=$Session.Target.Serial
    if($Session.Facing -ne 'front' -or -not (Safe-Serial $serial)){
        throw 'Screen Fill Light is available for a front-camera session.'
    }
    $companion='local.adm.companion'
    $fillPackage=if($Session.PSObject.Properties['FillPackage']){$Session.FillPackage}else{$script:fillPackage}
    if($Enable -and (Run-Adb "-s $serial shell pm path $companion") -match '(?m)^package:'){$fillPackage=$companion}
    $closeAction=if($fillPackage -eq $companion){"start -n $companion/.FillLightActivity --ez adm_stop true"}else{"force-stop $fillPackage"}
    if($Enable){
        $Session | Add-Member -NotePropertyName FillPackage -NotePropertyValue $fillPackage -Force
        $package=Run-Adb "-s $serial shell pm path $fillPackage"
        if($package -notmatch '(?m)^package:'){throw 'Build and install the optional Screen Fill Light helper on this phone first.'}
        $result=Run-Adb "-s $serial shell am start -W -n $fillPackage/.FillLightActivity" 5500
        if($result -notmatch '(?m)^Status:\s+ok\s*$'){throw 'Android did not confirm opening the Screen Fill Light.'}
        $deadline=[datetime]::UtcNow.AddSeconds(3)
        do{
            $visible=Run-Adb "-s $serial shell dumpsys window displays" 1200
            if($visible -match '(?m)^\s*mCurrentFocus=.*local\.adm\.(?:screenfill|companion)/(?:local\.adm\.(?:screenfill|companion))?\.FillLightActivity'){break}
            Start-Sleep -Milliseconds 125
        }while([datetime]::UtcNow -lt $deadline)
        if($visible -notmatch '(?m)^\s*mCurrentFocus=.*local\.adm\.(?:screenfill|companion)/(?:local\.adm\.(?:screenfill|companion))?\.FillLightActivity'){
            [void](Run-Adb "-s $serial shell am $closeAction")
            throw 'The white screen did not become visible. Unlock the phone and retry.'
        }
    }else{
        $result=Run-Adb "-s $serial shell am $closeAction"
        if($null -eq $result){
            $alternate=Get-Target $Session.Device (Get-Connected)
            if($alternate -and $alternate.Serial -ne $serial -and (Safe-Serial $alternate.Serial)){
                $result=Run-Adb "-s $($alternate.Serial) shell am $closeAction"
            }
        }
        if($null -eq $result){throw 'Android did not confirm closing the helper. Tap the white phone display to close it.'}
    }
    $Session.FillOn=$Enable
    $Session.FillChecked=[datetime]::UtcNow
}

function Update-CameraFillLight($Session) {
    $now=[datetime]::UtcNow
    if(-not $Session.FillOn -or ($now-$Session.FillChecked).TotalSeconds -lt 4){return}
    $Session.FillChecked=$now
    $activities=Run-Adb "-s $($Session.Target.Serial) shell dumpsys activity activities" 1500
    if($activities -match '(?im)^\s*(?:topResumedActivity|mResumedActivity)\s*[:=]'){
        $Session.FillOn=$activities -match '(?im)^\s*(?:topResumedActivity|mResumedActivity)\s*[:=].*local\.adm\.(?:screenfill|companion)/(?:local\.adm\.(?:screenfill|companion))?\.FillLightActivity'
    }
}

function Invoke-CameraPanelAction($Session,[string]$Action) {
    if($Session.Busy){return}
    $Session.Busy=$true
    $form=$Session.Form
    try{
        if($script:cameraActions.ContainsKey($Action)){Invoke-CameraShortcut $Session $Action;return}
        switch($Action){
            'Screen fill' {
                Set-CameraFillLight $Session (-not $Session.FillOn)
                return
            }
            'Preset' {Set-CameraPreset $Session;return}
            'Browse' {
                $dialog=New-Object Windows.Forms.FolderBrowserDialog
                try{
                    $dialog.SelectedPath=$Session.Controls.Folder.Text
                    if($dialog.ShowDialog($form) -eq 'OK'){$Session.Controls.Folder.Text=$dialog.SelectedPath}
                }finally{$dialog.Dispose()}
                return
            }
            'Modes' {
                $target=Get-CameraTarget $Session.Device $Session.Controls.Connection.Text
                if(-not $target){throw 'The selected connection is unavailable.'}
                $modes=@(Get-CameraModes $target | Where-Object Facing -eq $Session.Facing)
                $lens=$Session.Controls.Lens
                $oldLens=$lens.Text
                $lens.Items.Clear()
                $lens.Items.AddRange([object[]](@('Auto')+@($modes.Id)))
                $lens.Text=$oldLens
                $choice=if($oldLens -eq 'Auto'){$modes | Select-Object -First 1}else{$modes | Where-Object Id -eq $oldLens}
                if($choice){
                    $resolution=$Session.Controls.Resolution
                    $oldSize=$resolution.Text
                    $resolution.Items.Clear()
                    $resolution.Items.AddRange([object[]]$choice.Sizes)
                    $resolution.Text=$oldSize
                }
                $description=($modes | ForEach-Object {"Lens $($_.Id): $($_.Fps -join ', ') FPS, $($_.Sizes.Count) sizes"}) -join "`r`n"
                [void][Windows.Forms.MessageBox]::Show($form,$description,'Available camera modes')
                return
            }
            'Stop' {
                if(-not (Confirm-Camera 'Stop this camera? Any active MKV will be finalized.' $form)){return}
                if(-not (Stop-CameraFeed $Session)){throw 'scrcpy did not close. Close its camera window and retry.'}
                Update-CameraSession $Session
                return
            }
        }
        $setting=$Session.Setting
        if($Action -in 'Apply','Save'){$setting=Get-CameraPanelSettings $Session}
        $target=Get-CameraTarget $Session.Device $setting.Connection
        if(-not $target){throw 'The selected connection is unavailable.'}
        $effective=Get-CameraEffective $Session.Device $Session.Facing $setting $target
        if($Action -in 'Apply','Save'){Test-CameraMode $target $Session.Facing $setting $effective}
        $change=if($Action -eq 'Record' -and -not $Session.Recording){'Starting MKV recording'}elseif($Action -eq 'Record'){'Finalizing MKV recording'}else{'Changing or restarting the camera'}
        $extra=if($Session.Recording){' The current MKV will be finalized.'}else{''}
        if(-not (Confirm-Camera "$change will briefly disconnect the feed.$extra Continue?" $form)){return}
        $recording=if($Action -eq 'Record' -and -not $Session.Recording){Get-RecordingPath $Session}else{''}
        Restart-CameraFeed $Session $target $setting $effective $recording
        if($Action -eq 'Save'){Save-CameraSetting $Session $setting $Session.Controls.Folder.Text.Trim()}
    }catch{
        [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'Camera controls')
    }finally{
        $Session.Busy=$false
        Update-CameraPanel $Session
    }
}

function Update-CameraSession($Session) {
    Read-CameraLog $Session
    Update-CameraFillLight $Session
    if($Session.PendingControl -and [datetime]::UtcNow -gt $Session.PendingControl.Until){
        $Session.ControlFeedback="$($Session.PendingControl.Name) was not confirmed. Retry or use the camera window shortcut."
        $Session.PendingControl=$null
    }
    if($Session.Child -and $Session.Child.Process.HasExited){
        $Session.ExitCode=$Session.Child.Process.ExitCode
        if($Session.Recording){$Session.LastRecording=$Session.Recording;$Session.Recording=''}
        Dispose-CameraChild $Session
        $Session.Ended=$true
    }
}

function Update-CameraPanel($Session) {
    if(-not $Session.Form -or $Session.Form.IsDisposed){return}
    $c=$Session.Controls
    $form=$Session.Form
    $window=Get-CameraWindow $Session
    if($Session.Place -and $window -ne [IntPtr]::Zero){
        $rect=Get-CameraWindowRect $window
        if($rect){
            $bounds=[Windows.Forms.Screen]::FromHandle($window).WorkingArea
            $x=if($rect.Right+12+$form.Width -le $bounds.Right){$rect.Right+12}
                elseif($rect.Left-12-$form.Width -ge $bounds.Left){$rect.Left-12}
                else{[math]::Max($bounds.Left,$bounds.Right-$form.Width)}
            $y=[math]::Max($bounds.Top,[math]::Min($rect.Top,$bounds.Bottom-$form.Height))
            $form.Location=New-Object Drawing.Point([int]$x,[int]$y)
            $Session.Place=$false
        }
    }
    $isLive=-not $Session.Ended -and $window -ne [IntPtr]::Zero
    $label=if($Session.Ended){"Ended ($($Session.ExitCode))"}elseif($isLive){$Session.Target.Transport}else{'Starting'}
    $c.Header.Text="$($Session.Device.Name)  |  $($Session.Facing) $($Session.CameraId)  |  $label"
    $c.Header.ForeColor=if($Session.Ended){[Drawing.Color]::LightCoral}else{[Drawing.Color]::PaleTurquoise}
    $elapsed=if($Session.Ended){'Ended'}else{([datetime]::UtcNow-$Session.Started).ToString('hh\:mm\:ss')}
    $fps=if($isLive -and ([datetime]::UtcNow-$Session.FpsAt).TotalSeconds -lt 4){$Session.Fps}else{'N/A'}
    $skip=if($fps -ne 'N/A'){$Session.Skipped}else{'N/A'}
    $c.Stats.Text="Configured: $($Session.Effective.Resolution), $($Session.Effective.Fps) FPS, $($Session.Effective.Rate), $($Session.Setting.Codec)`r`nDecoded texture: $($Session.Actual)   Rendered FPS: $fps   Skipped / sample: $skip`r`nEncoder: $($Session.Encoder)   Measured bitrate: N/A`r`nSession: $elapsed"
    $battery=$script:cameraTelemetry[$Session.Target.Serial]
    $c.Battery.Text=if($Session.Ended){'Telemetry ended'}elseif($battery){$battery.Text}else{'Waiting for battery data'}
    $c.Battery.ForeColor=if($Session.Ended -or -not $battery){[Drawing.Color]::Silver}else{$battery.Color}
    $recordText=if($Session.Recording -and $Session.RecordStarted){
        "Recording $(([datetime]::UtcNow-$Session.RecordStarted).ToString('hh\:mm\:ss'))  $([IO.Path]::GetFileName($Session.Recording))"
    }elseif($Session.Recording){'Starting MKV recording'}elseif($Session.LastRecording){"Last MKV: $([IO.Path]::GetFileName($Session.LastRecording))"}else{'MKV recording off'}
    $status=if($Session.Warning){$Session.Warning}else{$Session.ControlFeedback}
    $c.Status.Text=($recordText,$status -join "`r`n")
    $c.Status.ForeColor=if($Session.Recording -or $Session.Warning){[Drawing.Color]::LightCoral}else{[Drawing.Color]::Silver}
    $c.Record.Text=if($Session.Recording){'Finish recording'}else{'Start recording'}
    $c.Record.Enabled=$isLive
    if($c.Fill){
        $c.Fill.Text=if($Session.FillOn){'Screen fill light off'}else{'Screen fill light on'}
        $c.Fill.Enabled=$isLive -or $Session.FillOn
    }
    $c.Stop.Enabled=-not $Session.Ended
    foreach($button in $c.Live){$button.Enabled=$isLive}
}

function Update-Cameras {
    if($script:pumpingCameras){return}
    $script:pumpingCameras=$true
    try {
        [Windows.Forms.Application]::DoEvents()
        $now=[datetime]::UtcNow
        if(($now-$script:cameraTick).TotalMilliseconds -lt 400){return}
        $script:cameraTick=$now
        foreach($session in @($script:cameraSessions.Values)){
            if($session.Busy){continue}
            Update-CameraSession $session
            if(-not $session.Ended -and $session.Form -and -not $session.Form.IsDisposed){
                $serial=$session.Target.Serial
                $battery=$script:cameraTelemetry[$serial]
                if(-not $battery -or ($now-$battery.At).TotalSeconds -ge 5){
                    $panel=@(Panel $session.Device.Name $session.Target ("camera:$($session.Device.Id):$serial"))
                    $batteryRows=@($panel | Where-Object {$_ -match '^(Battery: .*\(|Temp:|ETA:|To |Telemetry unavailable|WARNING:|CAUTION:)'})
                    $color=if(($batteryRows -join ' ') -match 'WARNING:|CAUTION:'){[Drawing.Color]::Salmon}
                        elseif(($batteryRows -join ' ') -match '\(Discharging\)'){[Drawing.Color]::Khaki}
                        elseif(($batteryRows -join ' ') -match '\(Charging\)|\(Full\)'){[Drawing.Color]::PaleGreen}
                        else{[Drawing.Color]::Silver}
                    $script:cameraTelemetry[$serial]=@{At=$now;Text=(($batteryRows -join "`r`n") -replace '(?<!\S)--(?!\S)','N/A');Color=$color}
                }
            }
            Update-CameraPanel $session
        }
    }finally{$script:pumpingCameras=$false}
}

function Camera-SessionsMenu {
    Clear-Host
    $list=@($script:cameraSessions.Values | Where-Object {$_.Child -and -not $_.Child.Process.HasExited} | Sort-Object Key)
    if(-not $list.Count){Write-Host 'No active managed cameras.';Pause-Menu;return}
    for($index=0;$index -lt $list.Count;$index++){
        $s=$list[$index]
        $record=if($s.Recording){'MKV recording'}else{'Preview'}
        Write-Host "[$($index+1)] $($s.Device.Name) / $($s.Facing) / $($s.Target.Transport) ($($s.Target.Serial)) / $record"
    }
    $pick=0
    if(-not [int]::TryParse((Read-Host 'Session number (Enter cancels)'),[ref]$pick) -or $pick -lt 1 -or $pick -gt $list.Count){return}
    $s=$list[$pick-1]
    switch((Read-Host '[P] Panel  [R] Restart  [S] Stop  [B] Back').ToUpperInvariant()){
        'P' {Show-CameraPanel $s}
        'R' {Show-CameraPanel $s;Invoke-CameraPanelAction $s 'Restart'}
        'S' {Show-CameraPanel $s;Invoke-CameraPanelAction $s 'Stop'}
    }
}

function Close-ManagedCameras {
    $active=@($script:cameraSessions.Values | Where-Object {$_.Child -and -not $_.Child.Process.HasExited})
    if(-not $active.Count){return $true}
    if((Read-Host 'Stop managed cameras, finalize recordings, and exit? [y/N]') -ne 'y'){return $false}
    foreach($session in $active){
        if(-not (Stop-CameraFeed $session)){
            Write-Host "Could not close $($session.Title). Close its camera window and try again."
            Pause-Menu
            return $false
        }
        Update-CameraSession $session
    }
    return $true
}
