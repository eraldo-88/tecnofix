# TECNOFIX - detects what is already done on this PC. Read only; used by the menu.

function Get-TecnofixApps {
    @(
        [pscustomobject]@{Id='Google.Chrome';Name='Google Chrome';Match='^Google Chrome$'}
        [pscustomobject]@{Id='SumatraPDF.SumatraPDF';Name='SumatraPDF';Match='^SumatraPDF'}
        [pscustomobject]@{Id='VideoLAN.VLC';Name='VLC';Match='^VLC media player'}
        [pscustomobject]@{Id='7zip.7zip';Name='7-Zip';Match='^7-Zip'}
        # Optional: offered in the list, never counted as pending.
        [pscustomobject]@{Id='9NKSQGP7F2NH';Name='WhatsApp';Match='^WhatsApp';Appx='*WhatsApp*';Optional=$true;About='Desde Microsoft Store.'}
        [pscustomobject]@{Id='Zoom.Zoom';Name='Zoom';Match='^Zoom( Workplace)?( \(.*\))?$';Optional=$true;About='Reuniones y clases.'}
        [pscustomobject]@{Id='Mozilla.Firefox.es-AR';Name='Firefox';Match='^Mozilla Firefox';Optional=$true;About='Segundo navegador, en espanol.'}
        [pscustomobject]@{Id='Adobe.Acrobat.Reader.64-bit';Name='Adobe Acrobat Reader';Match='^Adobe (Acrobat|Reader)';Optional=$true;About='Formularios y firmas en PDF.'}
        [pscustomobject]@{Id='RustDesk.RustDesk';Name='RustDesk';Match='^RustDesk';Optional=$true;About='Soporte remoto. Queda instalado como servicio.'}
    )
}
function Get-InstalledNames {
    @(Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        ForEach-Object { $_.DisplayName } | Where-Object { $_ })
}
function Get-OfficeState([string[]]$Names) {
    $c2r=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    $suites=@([string]$c2r.ProductReleaseIds -split ',' | Where-Object { $_ -and $_ -notmatch '^(OneNote|Visio|Project|Lync|OneDrive)' })
    if ($suites.Count) { return "Microsoft Office: $($c2r.ProductReleaseIds)" }
    $other=@($Names | Where-Object { $_ -match '^(Microsoft (Office|365)\b|LibreOffice)' -and $_ -notmatch 'Update|Language|MUI|Proof|Add-in|Hub' })
    if ($other.Count) { return $other[0] }
    return ''
}
function Test-Value([string]$Path,[string]$Name,$Expected) {
    $p=Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    return ($null -ne $p -and [string]$p.$Name -eq [string]$Expected)
}
function Get-OptimizationPending {
    $pending=@()
    if (-not ((Test-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0) -and (Test-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0) -and (Test-Value 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0))) { $pending+='navegadores en segundo plano' }
    $xbox=@(foreach ($s in 'XblAuthManager','XblGameSave','XboxNetApiSvc') { $p=Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$s" -ErrorAction SilentlyContinue; if ($p -and [int]$p.Start -ne 4) { $s } })
    if ($xbox.Count -or -not (Test-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0)) { $pending+='Xbox y captura' }
    if (-not ((Test-Value 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' 0) -and (Test-Value 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0) -and (Test-Value 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0))) { $pending+='animaciones y transparencia' }
    if (-not ((Test-Value 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0) -and (Test-Value 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0)) -and $pending -notcontains 'Xbox y captura') { $pending+='Xbox y captura' }
    # Intermediate level tweaks, read from the engine catalog.
    $system=if ([Environment]::OSVersion.Version.Build -ge 22000) {'11'} else {'10'}
    foreach ($tweak in @(& (Join-Path $PSScriptRoot 'tecnofix.ps1') -ListTweaks)) {
        # Tweaks that uninstall apps are not pending work: on a PC in use they are chosen in the list.
        if ($tweak.Rank -gt 2 -or $tweak.Appx -or ($tweak.Os -and $tweak.Os -ne $system)) { continue }
        $missing=@($tweak.Reg | Where-Object { (-not $_.Os -or $_.Os -eq $system) -and -not (Test-Value $_.Path $_.Name $_.Value) }).Count
        if ($missing) { $pending+=$tweak.Name }
    }
    $run=Get-Item -LiteralPath 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
    if ($run -and @($run.GetValueNames() | Where-Object { $_ -in 'com.squirrel.Teams.Teams','Teams','Spotify','Discord','Steam','EpicGamesLauncher' }).Count) { $pending+='programas en el inicio' }
    $pending
}
function Test-OneDriveRedirect {
    $key=Get-Item -LiteralPath 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction SilentlyContinue
    if (-not $key) { return $false }
    return [bool]@($key.GetValueNames() | Where-Object { [string]$key.GetValue($_) -match '\\OneDrive[^\\]*(\\|$)' }).Count
}
function Test-OneDriveInstalled {
    foreach ($key in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe') { if (Test-Path -LiteralPath $key) { return $true } }
    foreach ($base in @($env:LOCALAPPDATA,$env:ProgramFiles,${env:ProgramFiles(x86)})) {
        if (-not $base) { continue }
        foreach ($sub in 'Microsoft\OneDrive\OneDrive.exe','Microsoft OneDrive\OneDrive.exe') { if (Test-Path -LiteralPath (Join-Path $base $sub)) { return $true } }
    }
    return $false
}
function Test-OneDriveLinked {
    foreach ($a in @(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue)) {
        $v=Get-ItemProperty -LiteralPath $a.PSPath
        if ($v.UserEmail -or $v.ConfiguredTenantId) { return $true }
    }
    return $false
}
function Get-UpdateState {
    foreach ($key in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        if (Test-Path -LiteralPath $key) { return [pscustomobject]@{Done=$false;Detail='Hay un reinicio pendiente'} }
    }
    try {
        $searcher=(New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
        $count=0
        # Same categories and title filter as the engine, so excluded offers are not reported.
        $allowed=@('0fa1201d-4330-4fa8-8ae9-b877473b6441','e6cf1350-c01b-414d-a61f-263d14d133b4','e0789628-ce08-4437-be74-2495b842f43b','28bc880e-0592-4cbf-8f95-c79b17911d5f','cd5ffd1e-e932-4e3a-bf74-18bf0b1bbd83')
        $r=$searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software' and BrowseOnly=0")
        if ([int]$r.ResultCode -ne 2) { throw "codigo $($r.ResultCode)" }
        for ($i=0; $i -lt $r.Updates.Count; $i++) {
            $u=$r.Updates.Item($i)
            $cats=@(for ($j=0; $j -lt $u.Categories.Count; $j++) { $u.Categories.Item($j).CategoryID })
            if (-not @($cats | Where-Object { $_ -in $allowed }).Count -or $cats -contains '3689bdc8-b205-4af4-8d4a-a63924c5e9d5' -or $u.InstallationBehavior.CanRequestUserInput -or $u.Title -match '(?i)preview|preliminar|aper[c\u00e7]u|insider|feature update|actualizaci.n de caracter.sticas|enablement package|paquete de habilitaci.n|^Windows (10|11),?\s+(version|versi.n)\s') { continue }
            $count++
        }
        $broken=@(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction SilentlyContinue | Where-Object { $_.ConfigManagerErrorCode -notin @(22,45) } | ForEach-Object { $_.HardwareID; $_.CompatibleID } | Where-Object { $_ })
        $optional=if ($broken.Count) {0,1} else {0}
        foreach ($browse in $optional) {
            $r=$searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver' and BrowseOnly=$browse")
            if ([int]$r.ResultCode -ne 2) { throw "codigo $($r.ResultCode)" }
            for ($i=0; $i -lt $r.Updates.Count; $i++) {
                $u=$r.Updates.Item($i)
                if (-not $u.DriverClass -or $u.DriverClass -eq 'Firmware' -or ($browse -and $broken -notcontains $u.DriverHardwareID)) { continue }
                $count++
            }
        }
        if ($count) { return [pscustomobject]@{Done=$false;Detail="$count pendientes"} }
        return [pscustomobject]@{Done=$true;Detail='Al dia'}
    } catch { return [pscustomobject]@{Done=$false;Detail="No se pudo comprobar: $($_.Exception.Message)"} }
}
function Get-OldTempMiB {
    $limit=(Get-Date).AddHours(-48)
    $sum=(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Temp') -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $limit } | Measure-Object Length -Sum).Sum
    [int]($sum/1MB)
}
function Get-TecnofixPlan {
    $names=Get-InstalledNames
    foreach ($app in Get-TecnofixApps | Where-Object { -not $_.Optional }) {
        $found=[bool](@($names | Where-Object { $_ -match $app.Match }).Count)
        [pscustomobject]@{Key='App';Id=$app.Id;Paso=$app.Name;Listo=$found;Detalle=$(if ($found) {'Instalado'} else {'Falta'})}
    }
    $office=Get-OfficeState $names
    [pscustomobject]@{Key='Office';Id='';Paso='Office';Listo=[bool]$office;Detalle=$(if ($office) {$office} else {'Falta'})}
    $u=Get-UpdateState
    [pscustomobject]@{Key='Updates';Id='';Paso='Windows Update y controladores';Listo=$u.Done;Detalle=$u.Detail}
    $opt=@(Get-OptimizationPending)
    [pscustomobject]@{Key='Optimization';Id='';Paso='Optimizaciones';Listo=(-not $opt.Count);Detalle=$(if ($opt.Count) {'Falta: '+($opt -join ', ')} else {'Aplicadas'})}
    $od=Test-OneDriveInstalled; $moved=Test-OneDriveRedirect
    $detail=if ($od -and (Test-OneDriveLinked)) {'Instalado, con una cuenta vinculada'} elseif ($od) {'Instalado, sin cuenta'} elseif ($moved) {'Desinstalado, pero hay carpetas que apuntan a OneDrive'} else {'No esta instalado'}
    [pscustomobject]@{Key='OneDrive';Id='';Paso='Quitar OneDrive';Listo=(-not $od -and -not $moved);Detalle=$detail}
    $left=@(foreach ($name in @(& (Join-Path $PSScriptRoot 'tecnofix.ps1') -ListTweaks | ForEach-Object { $_.Appx })) {
        try { if (Get-AppxPackage -Name $name -ErrorAction Stop | Where-Object { -not $_.NonRemovable }) { $name } } catch { }
    }).Count
    if ($left) { [pscustomobject]@{Key='Apps';Id='';Paso='Apps de Windows que sobran';Listo=$true;Detalle="$left instaladas (Programas > Quitar programas)"} }
    $mib=Get-OldTempMiB
    [pscustomobject]@{Key='Cleanup';Id='';Paso='Temporales';Listo=($mib -lt 50);Detalle="$mib MiB de mas de 48 h"}
}
