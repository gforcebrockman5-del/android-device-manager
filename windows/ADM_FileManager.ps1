param([Parameter(Mandatory)][string]$ContextFile)
$ErrorActionPreference = 'Stop'
$context = ConvertFrom-Json ([IO.File]::ReadAllText($ContextFile))
[IO.File]::Delete($ContextFile)
$core = Join-Path $context.ModuleDirectory 'ADM_FileManager_Adb.ps1'
. ([scriptblock]::Create([IO.File]::ReadAllText($core)))
Add-Type -AssemblyName System.Windows.Forms,System.Drawing,Microsoft.VisualBasic
[Windows.Forms.Application]::EnableVisualStyles()

$prefs = @{Local=$env:USERPROFILE; Selected=''; Remote=@{}; Favorites=@{Local=@();Android=@()};
    Width=1120; Height=720; X=$null; Y=$null; Verify=$true}
if ([IO.File]::Exists($context.Preferences)) {
    try {
        $old = ConvertFrom-Json ([IO.File]::ReadAllText($context.Preferences))
        foreach ($key in 'Local','Selected','Width','Height','X','Y','Verify') {
            if ($old.PSObject.Properties[$key]) { $prefs[$key]=$old.$key }
        }
        foreach ($entry in $old.Remote.PSObject.Properties) {$prefs.Remote[$entry.Name]=$entry.Value}
        foreach ($side in 'Local','Android') {$prefs.Favorites[$side]=@($old.Favorites.$side | Where-Object {$_})}
    } catch {}
}
$script:device = $null
$script:worker = $null
$script:jobs = [Collections.Generic.List[object]]::new()
$script:paused = $false
$script:bulkConflict = ''
$bg=[Drawing.Color]::FromArgb(31,33,38)
$fg=[Drawing.Color]::WhiteSmoke

function New-FmControl($Type,$Parent) {
    $control=New-Object "Windows.Forms.$Type"
    $control.BackColor=$bg
    $control.ForeColor=$fg
    if ($Parent) { $Parent.Controls.Add($control) }
    $control
}
function New-FmBar($Parent) {
    $bar=New-FmControl FlowLayoutPanel $Parent
    $bar.Dock='Fill';$bar.WrapContents=$false;$bar.AutoScroll=$true
    $bar
}
function New-FmButton($Parent,$Text,$Action,$Tag) {
    $button=New-FmControl Button $Parent
    $button.Text=$Text;$button.AutoSize=$true;$button.Tag=$Tag
    $button.FlatStyle='Flat'
    $button.Add_Click($Action)
    $button
}
function Set-FmStatus([string]$Message) { $status.Text=$Message }
function Invoke-FmGui([scriptblock]$Action) {
    try { & $Action } catch { Set-FmStatus $_.Exception.Message }
}
function Ask-FmText($Title,$Default) {
    [Microsoft.VisualBasic.Interaction]::InputBox($Title,'Android File Manager',$Default)
}
function Format-FmBytes($Value) {
    if ($null -eq $Value) { return '-' }
    if ($Value -ge 1GB) { return '{0:N2} GB' -f ($Value/1GB) }
    if ($Value -ge 1MB) { return '{0:N2} MB' -f ($Value/1MB) }
    if ($Value -ge 1KB) { return '{0:N1} KB' -f ($Value/1KB) }
    "$Value B"
}
function Normalize-FmDirectory($Pane,[string]$Path) {
    if (!$Pane.Remote) {
        if (![IO.Path]::IsPathRooted($Path)) { throw 'Enter a full Windows directory path.' }
        return [IO.Path]::GetFullPath($Path)
    }
    if (!$Path.StartsWith('/') -or $Path.IndexOf([char]0) -ge 0) {throw 'Enter an absolute Android directory.'}
    $parts=[Collections.Generic.List[string]]::new()
    foreach($piece in $Path.Split('/')){
        if (!$piece -or $piece -eq '.') {continue}
        if ($piece -eq '..') {if($parts.Count){$parts.RemoveAt($parts.Count-1)};continue}
        $parts.Add($piece)
    }
    '/' + ($parts -join '/')
}
function Read-FmListing($Pane,[string]$Path) {
    if ($Pane.Remote) {
        if (!$script:device) {throw 'Choose an authorized Android device.'}
        @(Get-FmRemoteEntries $context.Adb $script:device.Serial $Path)
    } else { @(Get-FmLocalEntries $Path) }
}
function Draw-FmListing($Pane) {
    $list=$Pane.List
    $filter=$Pane.Filter.Text
    $list.BeginUpdate()
    try{
        $list.Items.Clear()
        $entries=$Pane.Entries | Where-Object {!$filter -or $_.Name.IndexOf($filter,[StringComparison]::OrdinalIgnoreCase) -ge 0}
        foreach($entry in ($entries | Sort-Object -Property $Pane.Sort -Descending:$Pane.Descending)){
            $item=New-Object Windows.Forms.ListViewItem($entry.Name)
            $item.Tag=$entry
            [void]$item.SubItems.Add((Format-FmBytes $entry.Bytes))
            [void]$item.SubItems.Add($entry.Kind)
            [void]$item.SubItems.Add($entry.Date.ToString('yyyy-MM-dd HH:mm'))
            [void]$list.Items.Add($item)
        }
    } finally {$list.EndUpdate()}
}
function Update-FmStorage($Pane) {
    try{
        if ($Pane.Remote) {
            $q=Quote-FmRemote $Pane.Current
            $raw=Invoke-FmRemoteChecked $context.Adb $script:device.Serial "df -k -- $q" 3500
            $columns=(($raw.Trim() -split '\r?\n')[-1].Trim() -split '\s+')
            if ($columns[3] -match '^\d+$') { $Pane.Storage.Text="Available: $(Format-FmBytes ([long]$columns[3]*1024))";return }
        } else {
            $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($Pane.Current))
            $Pane.Storage.Text="Available: $(Format-FmBytes $drive.AvailableFreeSpace)";return
        }
    } catch {}
    $Pane.Storage.Text='Available storage unknown'
}
function Open-FmDirectory($Pane,[string]$Path,[switch]$History) {
    $normal=Normalize-FmDirectory $Pane $Path
    $entries=@(Read-FmListing $Pane $normal)
    if (!$History -and $normal -cne $Pane.Current) {
        while ($Pane.Position -lt $Pane.History.Count-1) {$Pane.History.RemoveAt($Pane.History.Count-1)}
        $Pane.History.Add($normal);$Pane.Position=$Pane.History.Count-1
    }
    $Pane.Current=$normal;$Pane.Path.Text=$normal;$Pane.Entries=$entries
    if ($Pane.Remote) {$prefs.Remote[$script:device.Serial]=$normal} else {$prefs.Local=$normal}
    Draw-FmListing $Pane
    Update-FmStorage $Pane
    Set-FmStatus "$($entries.Count) items"
}
function Get-FmSelection($Pane) { @($Pane.List.SelectedItems | ForEach-Object {$_.Tag}) }
function Move-FmHistory($Pane,[int]$Delta) {
    $index=$Pane.Position+$Delta
    if ($index -ge 0 -and $index -lt $Pane.History.Count) {
        Open-FmDirectory $Pane $Pane.History[$index] -History
        $Pane.Position=$index
    }
}
function Update-FmFavorites($Pane) {
    $Pane.Favorites.Items.Clear()
    $paths=@($prefs.Favorites[$Pane.Side])
    if ($Pane.Remote) {
        $root='/sdcard'
        $paths=@($root,'/sdcard/DCIM','/sdcard/DCIM/Camera','/sdcard/Download','/sdcard/Documents',
            '/sdcard/Pictures','/sdcard/Movies','/sdcard/Music','/sdcard/Pictures/Screenshots')+$paths
        if ($script:device) {
            try{
                $paths+=@(Get-FmRemoteEntries $context.Adb $script:device.Serial '/storage' |
                    Where-Object {$_.Kind -eq 'Folder' -and $_.Name -notin 'emulated','self'} | ForEach-Object Path)
            } catch {}
        }
    }
    foreach ($path in ($paths | Where-Object {$_} | Select-Object -Unique)) {[void]$Pane.Favorites.Items.Add($path)}
}
function Edit-FmFavorite($Pane) {
    if (!$Pane.Current) {return}
    $key=$Pane.Side
    if ($prefs.Favorites[$key] -contains $Pane.Current) {
        $prefs.Favorites[$key]=@($prefs.Favorites[$key] | Where-Object {$_ -cne $Pane.Current})
        Set-FmStatus 'Favorite removed.'
    } else {
        $prefs.Favorites[$key]=@($prefs.Favorites[$key])+@($Pane.Current)
        Set-FmStatus 'Favorite added.'
    }
    Update-FmFavorites $Pane
}

function New-FmPane($Container,[bool]$Remote) {
    $table=New-FmControl TableLayoutPanel $Container
    $table.Dock='Fill';$table.ColumnCount=1;$table.RowCount=6;$table.Padding=[Windows.Forms.Padding]::new(6)
    foreach($height in 30,34,32,32){[void]$table.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',$height))}
    [void]$table.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100))
    [void]$table.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute',24))
    $pane=[pscustomobject]@{Remote=$Remote;Side=if($Remote){'Android'}else{'Local'};Current='';Entries=@();
        History=[Collections.Generic.List[string]]::new();Position=-1; Sort='Name';Descending=$false;
        Selector=$null; List=$null; Storage=$null; Path=$null; Filter=$null; Favorites=$null}
    $title=New-FmBar $table
    $name=New-FmControl Label $title
    $name.Text=if($Remote){'Android'}else{'Windows'};$name.AutoSize=$true
    $pane.Selector=New-FmControl ComboBox $title
    $pane.Selector.DropDownStyle='DropDownList';$pane.Selector.Width=270;$pane.Selector.Tag=$pane
    $nav=New-FmBar $table
    $null=New-FmButton $nav 'Back' {param($sender,$eventArgs) Invoke-FmGui {Move-FmHistory $sender.Tag -1}} $pane
    $null=New-FmButton $nav 'Forward' {param($sender,$eventArgs) Invoke-FmGui {Move-FmHistory $sender.Tag 1}} $pane
    $null=New-FmButton $nav 'Up' {param($sender,$eventArgs) Invoke-FmGui {$p=$sender.Tag;if($p.Current){Open-FmDirectory $p (Get-FmParent $p.Remote $p.Current)}}} $pane
    $null=New-FmButton $nav 'Refresh' {param($sender,$eventArgs) Invoke-FmGui {$p=$sender.Tag;if($p.Current){Open-FmDirectory $p $p.Current -History}}} $pane
    $pane.Favorites=New-FmControl ComboBox $nav
    $pane.Favorites.Width=150;$pane.Favorites.DropDownStyle='DropDownList';$pane.Favorites.Tag=$pane
    $pane.Favorites.Add_SelectionChangeCommitted({param($sender,$eventArgs) Invoke-FmGui {Open-FmDirectory $sender.Tag ([string]$sender.SelectedItem)}})
    $null=New-FmButton $nav 'Favorite +/-' {param($sender,$eventArgs) Edit-FmFavorite $sender.Tag} $pane
    $pane.Path=New-FmControl TextBox $table
    $pane.Path.Dock='Fill';$pane.Path.Tag=$pane
    $pane.Path.Add_KeyDown({param($sender,$eventArgs)
        if($eventArgs.KeyCode -eq 'Enter'){$eventArgs.SuppressKeyPress=$true;Invoke-FmGui {Open-FmDirectory $sender.Tag $sender.Text}}
    })
    $filterBar=New-FmBar $table
    $caption=New-FmControl Label $filterBar;$caption.Text='Filter name';$caption.AutoSize=$true
    $pane.Filter=New-FmControl TextBox $filterBar
    $pane.Filter.Width=220;$pane.Filter.Tag=$pane
    $pane.Filter.Add_TextChanged({param($sender,$eventArgs) Draw-FmListing $sender.Tag})
    $pane.List=New-FmControl ListView $table
    $pane.List.Dock='Fill';$pane.List.View='Details';$pane.List.FullRowSelect=$true
    $pane.List.HideSelection=$false;$pane.List.MultiSelect=$true;$pane.List.Tag=$pane
    foreach($column in @(@('Name',220),@('Size',75),@('Type',75),@('Modified',130))){
        [void]$pane.List.Columns.Add($column[0],$column[1])
    }
    $pane.List.Add_ColumnClick({param($sender,$eventArgs)
        $p=$sender.Tag;$key=@('Name','Bytes','Kind','Date')[$eventArgs.Column]
        $p.Descending=$p.Sort -eq $key -and !$p.Descending;$p.Sort=$key;Draw-FmListing $p
    })
    $pane.List.Add_DoubleClick({param($sender,$eventArgs) Invoke-FmGui {
        $entry=@(Get-FmSelection $sender.Tag) | Select-Object -First 1
        if($entry.Kind -eq 'Folder'){Open-FmDirectory $sender.Tag $entry.Path}
    }})
    $pane.Storage=New-FmControl Label $table
    $pane.Storage.Dock='Fill'
    $pane
}

function Resolve-FmConflict($Name,[bool]$AllowOverwrite) {
    if ($script:bulkConflict -and ($script:bulkConflict -ne 'Overwrite' -or $AllowOverwrite)) {
        return $script:bulkConflict
    }
    $dialog=New-Object Windows.Forms.Form
    $dialog.Text='Destination already exists';$dialog.Width=470;$dialog.Height=165
    $dialog.StartPosition='CenterParent';$dialog.BackColor=$bg;$dialog.ForeColor=$fg
    $table=New-FmControl TableLayoutPanel $dialog;$table.Dock='Fill';$table.ColumnCount=1
    $label=New-FmControl Label $table;$label.Text=$Name;$label.AutoSize=$true
    $remember=New-FmControl CheckBox $table;$remember.Text='Use this choice for remaining conflicts';$remember.AutoSize=$true
    $bar=New-FmBar $table
    foreach($action in @('Overwrite','Skip','Rename')){
        if($action -eq 'Overwrite' -and !$AllowOverwrite){continue}
        $null=New-FmButton $bar $action {param($sender,$eventArgs)
            $sender.FindForm().Tag=$sender.Tag
            $sender.FindForm().Close()
        } $action
    }
    [void]$dialog.ShowDialog($form)
    $choice=if($dialog.Tag){$dialog.Tag}else{'Skip'}
    if($remember.Checked){$script:bulkConflict=$choice}
    $dialog.Dispose()
    $choice
}
function Get-FmDestination($Target,$Entry,[bool]$Transfer) {
    $name=$Entry.Name
    $overwrite=$false
    while($true){
        try {Assert-FmName $name $Target.Remote}
        catch {$name=Ask-FmText $_.Exception.Message ''; if(!$name){return};continue}
        $destination=Join-FmPath $Target.Remote $Target.Current $name
        $exists=if($Target.Remote){Test-FmRemoteExists $context.Adb $script:device.Serial $destination}
            else{[bool](Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue)}
        if(!$exists){break}
        $known=$Target.Entries | Where-Object {$_.Name -ceq $name} | Select-Object -First 1
        $allow=$Transfer -and $Entry.Kind -eq 'File' -and $known.Kind -eq 'File'
        switch(Resolve-FmConflict $destination $allow){
            'Skip' {return}
            'Overwrite' {$overwrite=$true}
            'Rename' {$name=Ask-FmText 'Enter a new filename' $name;if(!$name){return}}
        }
        if($overwrite){break}
    }
    [pscustomobject]@{Path=$destination;Overwrite=$overwrite}
}
function Queue-FmItems($Source,$Target,$Entries) {
    if (!$script:device -or !$Source.Current -or !$Target.Current) {throw 'Open a local and Android directory first.'}
    if (!$Entries.Count) {throw 'Select one or more files or folders.'}
    $script:bulkConflict=''
    foreach($entry in $Entries){
        if($entry.Kind -notin 'File','Folder'){continue}
        $destination=Get-FmDestination $Target $entry $true
        if(!$destination){continue}
        $job=[pscustomobject]@{
            Name=$entry.Name; Source=$entry.Path; Destination=$destination.Path; Kind=$entry.Kind; Bytes=$entry.Bytes;
            Direction=if($Source.Remote){'Pull'}else{'Push'}; Serial=$script:device.Serial; Transport=$script:device.Transport;
            Overwrite=$destination.Overwrite; Verify=$verify.Checked; State='Queued'; Detail=''; Elapsed=''; Item=$null}
        $item=New-Object Windows.Forms.ListViewItem($job.Name)
        $item.Tag=$job;$item.ToolTipText="$($job.Source) -> $($job.Destination)"
        foreach($value in $job.Direction,$job.Transport,$job.Serial,$job.State,(Format-FmBytes $job.Bytes),''){[void]$item.SubItems.Add($value)}
        $job.Item=$item;$script:jobs.Add($job);[void]$queue.Items.Add($item)
    }
    Set-FmStatus 'Transfers added to the queue.'
}

function Update-FmQueue {
    if ($script:worker) {
        $work=$script:worker
        $elapsed=[datetime]::UtcNow-$work.Start
        $work.Job.Item.SubItems[6].Text=$elapsed.ToString('hh\:mm\:ss')
        if ($work.Async.IsCompleted) {
            try{
                $result=@($work.PowerShell.EndInvoke($work.Async)) | Select-Object -Last 1
                if(!$result){throw ($work.PowerShell.Streams.Error | Out-String)}
            } catch {$result=[pscustomobject]@{State='Failed';Detail=$_.Exception.Message;Bytes=$null}}
            $work.PowerShell.Dispose()
            $job=$work.Job;$job.State=$result.State;$job.Detail=$result.Detail
            $job.Item.SubItems[4].Text=$job.State
            if ($null -ne $result.Bytes) {
                $job.Item.SubItems[5].Text=Format-FmBytes $result.Bytes
            }
            $job.Item.ToolTipText="$($job.Source) -> $($job.Destination) $($job.Detail)"
            if($job.State -in 'Failed','Canceled'){ $script:paused=$true }
            Set-FmStatus "$($job.State): $($job.Name). $($job.Detail)"
            $script:worker=$null
        }
    }
    if (!$script:worker -and !$script:paused) {
        $next=$script:jobs | Where-Object State -eq 'Queued' | Select-Object -First 1
        if($next){
            $control=[hashtable]::Synchronized(@{Cancel=$false})
            $ps=[powershell]::Create()
            [void]$ps.AddScript('param($Path,$Adb,$Job,$Control) . ([scriptblock]::Create([IO.File]::ReadAllText($Path))); Invoke-FmTransfer $Adb $Job $Control').
                AddArgument($core).AddArgument($context.Adb).AddArgument($next).AddArgument($control)
            $next.State='Transferring';$next.Item.SubItems[4].Text=$next.State
            $script:worker=@{PowerShell=$ps;Async=$ps.BeginInvoke();Control=$control;Job=$next;Start=[datetime]::UtcNow}
        }
    }
    $done=@($script:jobs | Where-Object State -notin 'Queued','Transferring').Count
    if($script:worker){
        $running=$script:worker.Job
        $progress.Style='Marquee';$queueSummary.Text="$done/$($script:jobs.Count) finished | $($running.Source) -> $($running.Destination)"
    }else{
        $progress.Style='Blocks';$progress.Value=0
        $queueSummary.Text=if($script:paused){"Paused | $done/$($script:jobs.Count) finished"}else{"$done/$($script:jobs.Count) finished"}
    }
}

function Invoke-FmOperation($Pane,[string]$Action) {
    if (!$Pane.Current) {throw 'Open a directory first.'}
    $serial=if($Pane.Remote){$script:device.Serial}
    $entries=@(Get-FmSelection $Pane)
    if($Action -eq 'New folder'){
        $name=Ask-FmText 'New folder name' ''
        if(!$name){return}
        Assert-FmName $name $Pane.Remote
        $dest=Join-FmPath $Pane.Remote $Pane.Current $name
        if($Pane.Remote){[void](Invoke-FmRemoteChecked $context.Adb $serial ('mkdir -- '+(Quote-FmRemote $dest)))}
        else{if(Test-Path -LiteralPath $dest){throw 'A destination with this name already exists.'};[void][IO.Directory]::CreateDirectory($dest)}
    }else{
        if(!$entries.Count){throw 'Select one or more items.'}
        if($Action -eq 'Copy path'){
            [Windows.Forms.Clipboard]::SetText(($entries.Path -join "`r`n"));return
        }
        if($Action -eq 'Properties'){
            $info=($entries | ForEach-Object {"$($_.Path) | $($_.Kind) | $(Format-FmBytes $_.Bytes) | $($_.Date)"}) -join "`r`n"
            [void][Windows.Forms.MessageBox]::Show($form,$info,'Properties');return
        }
        if($entries.Kind -contains 'Link' -or $entries.Kind -contains 'Special'){throw 'Select regular files or directories.'}
        if($Action -eq 'Delete'){
            if([Windows.Forms.MessageBox]::Show($form,"Permanently delete $($entries.Count) selected item(s)?",'Delete','YesNo','Warning','Button2') -ne 'Yes'){return}
            foreach($entry in $entries){
                if((Get-FmParent $Pane.Remote $entry.Path) -cne $Pane.Current){throw 'Selection is no longer inside the current directory.'}
                if($Pane.Remote){[void](Invoke-FmRemoteChecked $context.Adb $serial ('rm -rf -- '+(Quote-FmRemote $entry.Path)) 0)}
                else{Remove-Item -LiteralPath $entry.Path -Recurse -Force -ErrorAction Stop}
            }
        }elseif($Action -eq 'Rename'){
            if($entries.Count -ne 1){throw 'Select exactly one item to rename.'}
            $name=Ask-FmText 'New name' $entries[0].Name
            if(!$name -or $name -ceq $entries[0].Name){return}
            Assert-FmName $name $Pane.Remote
            $dest=Join-FmPath $Pane.Remote $Pane.Current $name
            Move-FmItem $Pane $entries[0] $dest $false
        }else{
            $another=Ask-FmText "$Action into this existing directory" $Pane.Current
            if(!$another){return}
            $another=Normalize-FmDirectory $Pane $another
            $target=[pscustomobject]@{Remote=$Pane.Remote;Current=$another;Entries=@(Read-FmListing $Pane $another)}
            $script:bulkConflict=''
            foreach($entry in $entries){
                $dest=Get-FmDestination $target $entry $false
                if($dest){Move-FmItem $Pane $entry $dest.Path ($Action -eq 'Copy to directory')}
            }
        }
    }
    Open-FmDirectory $Pane $Pane.Current -History
}
function Move-FmItem($Pane,$Entry,$Destination,[bool]$Copy) {
    $separation=if($Pane.Remote){'/'}else{'\'}
    if ($Destination.StartsWith($Entry.Path+$separation,[StringComparison]::OrdinalIgnoreCase)) {throw 'Choose a destination outside the source directory.'}
    if($Pane.Remote){
        $src=Quote-FmRemote $Entry.Path;$dest=Quote-FmRemote $Destination
        $operation=if($Copy){"cp -aT -- $src $dest"}else{"mv -nT -- $src $dest && [ ! -e $src ]"}
        [void](Invoke-FmRemoteChecked $context.Adb $script:device.Serial "if [ -e $dest ] || [ -L $dest ]; then echo 'Destination exists'; false; else $operation; fi" 0)
    } elseif ($Copy) {
        if(Test-Path -LiteralPath $Destination){throw 'Destination exists.'}
        Copy-Item -LiteralPath $Entry.Path -Destination $Destination -Recurse -ErrorAction Stop
    } elseif ($Entry.Kind -eq 'Folder') { [IO.Directory]::Move($Entry.Path,$Destination) }
    else { [IO.File]::Move($Entry.Path,$Destination) }
}

$form=New-Object Windows.Forms.Form
$form.Text='Android File Manager';$form.BackColor=$bg;$form.ForeColor=$fg
$form.Size=[Drawing.Size]::new([math]::Max(850,$prefs.Width),[math]::Max(530,$prefs.Height))
$form.MinimumSize=[Drawing.Size]::new(850,530)
if ($null -ne $prefs.X -and $null -ne $prefs.Y) {
    $point=[Drawing.Point]::new($prefs.X,$prefs.Y)
    if ([Windows.Forms.Screen]::FromPoint($point).WorkingArea.Contains($point)) {$form.StartPosition='Manual';$form.Location=$point}
}
$layout=New-FmControl TableLayoutPanel $form
$layout.Dock='Fill';$layout.ColumnCount=1;$layout.RowCount=6
foreach($row in @(@('Percent',70),@('Absolute',38),@('Absolute',22),@('Percent',30),@('Absolute',40),@('Absolute',35))){
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new($row[0],[float]$row[1]))
}
$split=New-FmControl SplitContainer $layout
$split.Dock='Fill'
$form.Add_Shown({if($split.Width -gt 300){$split.SplitterDistance=[int]($split.Width/2)}})
$local=New-FmPane $split.Panel1 $false
$remote=New-FmPane $split.Panel2 $true
$actions=New-FmBar $layout
$null=New-FmButton $actions 'Push to Android' {Invoke-FmGui {Queue-FmItems $local $remote @(Get-FmSelection $local)}} $null
$null=New-FmButton $actions 'Pull to PC' {Invoke-FmGui {Queue-FmItems $remote $local @(Get-FmSelection $remote)}} $null
$verify=New-FmControl CheckBox $actions
$verify.Text='Verify files with SHA-256';$verify.Checked=$prefs.Verify;$verify.AutoSize=$true
$queueSummary=New-FmControl Label $layout;$queueSummary.Dock='Fill';$queueSummary.AutoEllipsis=$true
$queue=New-FmControl ListView $layout
$queue.Dock='Fill';$queue.View='Details';$queue.FullRowSelect=$true;$queue.ShowItemToolTips=$true
foreach($column in @(@('Transfer',230),@('Direction',75),@('Link',75),@('Endpoint',150),@('Status',150),@('Source size',90),@('Elapsed',80))){
    [void]$queue.Columns.Add($column[0],$column[1])
}
$queue.Add_SelectedIndexChanged({if($queue.SelectedItems.Count){
    $j=$queue.SelectedItems[0].Tag
    Set-FmStatus "$($j.Source) -> $($j.Destination) $($j.Detail)"
}})
$queueBar=New-FmBar $layout
$progress=New-FmControl ProgressBar $queueBar;$progress.Width=130
$null=New-FmButton $queueBar 'Cancel current' {if($script:worker){$script:worker.Control.Cancel=$true}} $null
$null=New-FmButton $queueBar 'Retry selected' {
    foreach($item in $queue.SelectedItems){
        $j=$item.Tag
        if($j.State -in 'Canceled','Failed'){$j.State='Queued';$j.Item.SubItems[4].Text='Queued';$j.Detail=''}
    }
    $script:paused=$false
} $null
$null=New-FmButton $queueBar 'Resume queue' {$script:paused=$false} $null
$null=New-FmButton $queueBar 'Clear completed' {
    foreach($job in @($script:jobs.ToArray())) {
        if($job.State -in 'SHA-256 verified','Size checked','ADB completed'){$queue.Items.Remove($job.Item);[void]$script:jobs.Remove($job)}
    }
} $null
$status=New-FmControl Label $layout
$status.Dock='Fill';$status.AutoEllipsis=$true

foreach($pane in $local,$remote){
    $menu=New-Object Windows.Forms.ContextMenuStrip
    $pane.List.ContextMenuStrip=$menu
    foreach($action in 'New folder','Rename','Copy to directory','Move to directory','Delete','Properties','Copy path'){
        $option=$menu.Items.Add($action)
        $option.Tag=@{Pane=$pane;Action=$action}
        $option.Add_Click({param($sender,$eventArgs) Invoke-FmGui {Invoke-FmOperation $sender.Tag.Pane $sender.Tag.Action}})
    }
    $pane.List.AllowDrop=$true
    $pane.List.Add_ItemDrag({param($sender,$eventArgs)
        $script:dragPane=$sender.Tag
        try{[void]$sender.DoDragDrop('ADM File Manager selection',[Windows.Forms.DragDropEffects]::Copy)}
        finally{$script:dragPane=$null}
    })
    $pane.List.Add_DragEnter({param($sender,$eventArgs)
        if(($script:dragPane -and $script:dragPane -ne $sender.Tag) -or
            ($sender.Tag.Remote -and $eventArgs.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop))){
            $eventArgs.Effect='Copy'
        }
    })
    $pane.List.Add_DragDrop({param($sender,$eventArgs) Invoke-FmGui {
        $target=$sender.Tag
        if($script:dragPane -and $script:dragPane -ne $target){
            Queue-FmItems $script:dragPane $target @(Get-FmSelection $script:dragPane)
        }elseif($target.Remote -and $eventArgs.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)){
            $entries=@(foreach($path in $eventArgs.Data.GetData([Windows.Forms.DataFormats]::FileDrop)){
                $file=Get-Item -LiteralPath $path -Force
                if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
                [pscustomobject]@{Name=$file.Name;Path=$file.FullName;Kind=if($file.PSIsContainer){'Folder'}else{'File'};
                    Bytes=if(!$file.PSIsContainer){$file.Length}}
            })
            Queue-FmItems $local $target $entries
        }
    }})
}
foreach($drive in [IO.DriveInfo]::GetDrives()){[void]$local.Selector.Items.Add($drive.Name)}
$local.Selector.Add_SelectionChangeCommitted({param($sender,$eventArgs) Invoke-FmGui {Open-FmDirectory $local ([string]$sender.SelectedItem)}})
$devices=@($context.Devices)
foreach($d in $devices){[void]$remote.Selector.Items.Add("$($d.Name) [$($d.Transport)] - $($d.Serial)")}
function Select-FmDevice($Index) {
    if($Index -lt 0 -or $Index -ge $devices.Count){return}
    $script:device=$devices[$Index];$prefs.Selected=$script:device.Serial
    $remote.Current='';$remote.Path.Clear();$remote.Entries=@();Draw-FmListing $remote
    $remote.History.Clear();$remote.Position=-1
    $remote.Storage.Text='Available storage unknown'
    $path=$prefs.Remote[$script:device.Serial]
    try{Open-FmDirectory $remote $(if($path){$path}else{'/sdcard'})}
    catch{if($path -and $path -ne '/sdcard'){Open-FmDirectory $remote '/sdcard'}else{throw}}
    Update-FmFavorites $remote
}
$remote.Selector.Add_SelectionChangeCommitted({param($sender,$eventArgs) Invoke-FmGui {Select-FmDevice $sender.SelectedIndex}})
$timer=New-Object Windows.Forms.Timer
$timer.Interval=350
$timer.Add_Tick({Invoke-FmGui {Update-FmQueue}})
$form.Add_FormClosing({param($sender,$eventArgs)
    if($script:worker){
        $eventArgs.Cancel=$true
        Set-FmStatus 'A transfer is active. Wait for it to finish or cancel it before closing.'
        return
    }
    if(($script:jobs | Where-Object State -eq 'Queued') -and [Windows.Forms.MessageBox]::Show($form,'Discard pending transfers?','Close','YesNo','Warning','Button2') -ne 'Yes'){
        $eventArgs.Cancel=$true;return
    }
    $timer.Stop()
    $bounds=if($form.WindowState -eq 'Normal'){$form.Bounds}else{$form.RestoreBounds}
    $prefs.Width=$bounds.Width;$prefs.Height=$bounds.Height;$prefs.X=$bounds.X;$prefs.Y=$bounds.Y;$prefs.Verify=$verify.Checked
    try {
        $temporary=$context.Preferences+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        [IO.File]::WriteAllText($temporary,(ConvertTo-Json $prefs -Depth 6))
        if ([IO.File]::Exists($context.Preferences)){[IO.File]::Replace($temporary,$context.Preferences,$context.Preferences+'.bak')}
        else{[IO.File]::Move($temporary,$context.Preferences)}
    } catch {}
})
$form.Add_Shown({
    Invoke-FmGui {Open-FmDirectory $local $(if([IO.Directory]::Exists($prefs.Local)){$prefs.Local}else{$env:USERPROFILE});Update-FmFavorites $local}
    if($devices.Count){
        $index=0
        $preferred=if($context.Selected){$context.Selected}else{$prefs.Selected}
        for($i=0;$i -lt $devices.Count;$i++){if($devices[$i].Serial -eq $preferred){$index=$i;break}}
        $remote.Selector.SelectedIndex=$index
        Invoke-FmGui {Select-FmDevice $index}
    }
    $timer.Start()
})
[Windows.Forms.Application]::Run($form)
