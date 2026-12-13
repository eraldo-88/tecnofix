# TECNOFIX - functions that bring OneDrive files back to the PC without losing any. Loaded by the engine; does nothing by itself.

# Known folders that OneDrive can take over, and their local names.
$script:ShellFolders=@{
    'Desktop'='Desktop';'{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}'='Desktop'
    'Personal'='Documents';'{F42EE2D3-909F-4907-8871-4C22FC0BF756}'='Documents';'{24D89E24-2F19-4534-9DDE-6A6671FBB8FE}'='Documents'
    'My Pictures'='Pictures';'{0DDD015D-B06C-45D5-8C4C-F59713854639}'='Pictures'
    'My Music'='Music';'{A0C69A99-21C8-4671-8703-7934162FCF1D}'='Music'
    'My Video'='Videos';'{35286A68-3C57-41A1-BBB1-0EAE73D76C95}'='Videos'
    '{374DE290-123F-4565-9164-39C4925E467B}'='Downloads';'{7D83EE9B-2244-4E70-B1F5-5393042AF1E4}'='Downloads'
}
$script:ShellKey='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'

function Get-OneDriveRoots {
    $roots=@(Get-ChildItem -LiteralPath $env:USERPROFILE -Directory -Filter 'OneDrive*' -ErrorAction SilentlyContinue | ForEach-Object FullName)
    foreach ($a in @(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue)) {
        $folder=(Get-ItemProperty -LiteralPath $a.PSPath -ErrorAction SilentlyContinue).UserFolder
        if ($folder -and (Test-Path -LiteralPath $folder)) { $roots+=$folder.TrimEnd('\') }
    }
    @($roots | Select-Object -Unique)
}
function Test-WorkAccount {
    foreach ($a in @(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue)) {
        if ((Get-ItemProperty -LiteralPath $a.PSPath -ErrorAction SilentlyContinue).ConfiguredTenantId) { return $true }
    }
    return $false
}
function Test-UnderRoot([string]$Path,$Roots) {
    if ($Path -match '\\OneDrive[^\\]*(\\|$)') { return $true }
    foreach ($root in $Roots) { if ($Path -eq $root -or $Path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}
# Files that are only in the cloud (offline or recalled on access). Throws if part of the tree cannot be read.
function Get-CloudFiles($Roots) {
    foreach ($root in $Roots) {
        $denied=@()
        Get-ChildItem -LiteralPath $root -Recurse -Force -File -ErrorAction SilentlyContinue -ErrorVariable denied | Where-Object { [int]$_.Attributes -band 0x401000 }
        if ($denied.Count) { throw "no se pudo revisar completa la carpeta $root" }
    }
}
function Set-AlwaysAvailable([string]$Root) {
    # Microsoft Learn, "Query and set Files On-Demand states": pinned = always available.
    $ErrorActionPreference='Continue'
    & (Join-Path $env:SystemRoot 'System32\attrib.exe') +P -U (Join-Path $Root '*') /s /d | Out-Null
}
# Asks OneDrive to download everything and waits while it advances. Returns the files still in the cloud.
function Wait-CloudDownload($Roots,[int]$StallSeconds=600,[int]$Step=15) {
    foreach ($root in $Roots) { Set-AlwaysAvailable $root }
    $last=-1; $still=0
    while ($true) {
        $left=@(Get-CloudFiles $Roots).Count
        if (-not $left) { return 0 }
        if ($left -eq $last) { $still+=$Step } else { $still=0; Write-Host "  OneDrive descargando: faltan $left archivos..." }
        if ($still -ge $StallSeconds) { return $left }
        $last=$left
        Start-Sleep -Seconds $Step
    }
}
# Known folders currently stored in OneDrive.
function Get-RedirectedFolders($Roots) {
    $key=Get-Item -LiteralPath $script:ShellKey -ErrorAction SilentlyContinue
    if (-not $key) { return }
    foreach ($name in $key.GetValueNames()) {
        $source=[Environment]::ExpandEnvironmentVariables([string]$key.GetValue($name,'',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)).TrimEnd('\')
        if (-not $source -or -not (Test-UnderRoot $source $Roots)) { continue }
        [pscustomobject]@{Name=$name;Source=$source;Local=$script:ShellFolders[$name]}
    }
}
function Get-FreeName([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $Path }
    $folder=Split-Path $Path -Parent; $base=[IO.Path]::GetFileNameWithoutExtension($Path); $ext=[IO.Path]::GetExtension($Path)
    for ($n=1; ; $n++) {
        $tag=if ($n -eq 1) {'(OneDrive)'} else {"(OneDrive $n)"}
        $candidate=Join-Path $folder "$base $tag$ext"
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
}
function Move-OneFile([string]$From,[string]$To) { [IO.File]::Move($From,$To) }
# All or nothing: if one file cannot be moved, the ones already moved go back. Existing files are never replaced.
function Move-Tree([string]$Source,[string]$Target,[string[]]$Skip=@()) {
    $errors=@()
    $all=@(Get-ChildItem -LiteralPath $Source -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable errors)
    if ($errors.Count) { throw "no se pudo leer completa la carpeta $Source" }
    $links=@($all | Where-Object { $_.PSIsContainer -and $_.LinkType })
    if ($links.Count) { throw "contiene un enlace a otra carpeta: $($links[0].FullName)" }
    $files=@($all | Where-Object { -not $_.PSIsContainer -and $_.Name -ne 'desktop.ini' -and $Skip -notcontains $_.Name })
    foreach ($file in $files) {
        try { ([IO.File]::Open($file.FullName,'Open','Read','None')).Dispose() } catch { throw "hay un archivo en uso: $($file.FullName)" }
    }
    $moved=New-Object Collections.Generic.List[object]
    $renamed=0
    try {
        foreach ($folder in @($Target)+@($all | Where-Object PSIsContainer | ForEach-Object { Join-Path $Target $_.FullName.Substring($Source.Length+1) })) {
            if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
        }
        foreach ($file in $files) {
            $wanted=Join-Path $Target $file.FullName.Substring($Source.Length+1)
            $destination=Get-FreeName $wanted
            Move-OneFile $file.FullName $destination
            $moved.Add(@($file.FullName,$destination))
            if ($destination -ne $wanted) { $renamed++ }
        }
    } catch {
        $reason=$_.Exception.Message; $stuck=0
        for ($i=$moved.Count-1; $i -ge 0; $i--) { try { Move-OneFile $moved[$i][1] $moved[$i][0] } catch { $stuck++ } }
        if ($stuck) { throw "fallo al mover ($reason); $stuck archivos quedaron en $Target" }
        throw "fallo al mover ($reason); no se cambio nada en esta carpeta"
    }
    # Only folders that ended up empty.
    foreach ($folder in @($all | Where-Object PSIsContainer | Sort-Object { $_.FullName.Length } -Descending)) {
        if (-not @(Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $folder.FullName -Force -ErrorAction SilentlyContinue }
    }
    [pscustomobject]@{Moved=$moved.Count;Renamed=$renamed}
}
function Set-ShellFolder([string]$Name,[string]$Local) {
    New-ItemProperty -LiteralPath $script:ShellKey -Name $Name -Value "%USERPROFILE%\$Local" -PropertyType ExpandString -Force | Out-Null
}
# Call only with OneDrive uninstalled and stopped: a move under a running sync client deletes the files in the cloud.
function Restore-LocalFiles($Roots) {
    if (Get-Process -Name OneDrive -ErrorAction SilentlyContinue) { throw 'OneDrive sigue en ejecucion: no se mueve ningun archivo.' }
    $done=@(); $problems=@()
    foreach ($group in @(Get-RedirectedFolders $Roots | Group-Object Source)) {
        $source=$group.Name; $local=@($group.Group | ForEach-Object Local | Where-Object { $_ } | Select-Object -First 1)[0]
        if (-not $local) { $problems+="la carpeta $source queda donde esta (tipo desconocido)"; continue }
        $target=Join-Path $env:USERPROFILE $local
        try {
            $result=[pscustomobject]@{Moved=0;Renamed=0}
            if (Test-Path -LiteralPath $source) { $result=Move-Tree $source $target }
            # The path changes only after the whole folder has arrived.
            foreach ($entry in $group.Group) { Set-ShellFolder $entry.Name $local }
            $done+="${local}: $($result.Moved) archivos al equipo"+$(if ($result.Renamed) {" ($($result.Renamed) con nombre repetido, marcados '(OneDrive)')"} else {''})
        } catch { $problems+="${local} sigue en ${source}: $($_.Exception.Message)" }
    }
    # Whatever else is in OneDrive, outside those folders.
    $pending=@(Get-RedirectedFolders $Roots | ForEach-Object Source)
    foreach ($root in $Roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        if (@(Get-ChildItem -LiteralPath $root -Force | Where-Object { $_.Name -match '^(Personal Vault|Almac.n personal)' }).Count) { $problems+='el Almacen personal de OneDrive queda solo en la nube' }
        if (@($pending | Where-Object { $_ -eq $root -or $_.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) }).Count) { $problems+="el resto de $root queda donde esta"; continue }
        try {
            $target=Join-Path $env:USERPROFILE ('Documents\Desde '+(Split-Path $root -Leaf))
            $skip=@(Get-ChildItem -LiteralPath $root -Force -File | Where-Object { $_.Name -match '^(Personal Vault|Almac.n personal)|^\.' } | ForEach-Object Name)
            if (-not @(Get-ChildItem -LiteralPath $root -Recurse -Force -File | Where-Object { $_.Name -ne 'desktop.ini' -and $skip -notcontains $_.Name }).Count) { continue }
            $result=Move-Tree $root $target $skip
            $done+="otros archivos: $($result.Moved) en $target"
        } catch { $problems+="quedan archivos en ${root}: $($_.Exception.Message)" }
    }
    [pscustomobject]@{Done=$done;Problems=$problems}
}
