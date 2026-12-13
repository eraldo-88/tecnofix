#requires -Version 5.1
<# TECNOFIX PostInstall 1.5 - Windows 10/11 x64, PowerShell 5.1.
   Installers from official sources / WinGet, no activation bypass.
   Run in the final user's administrator session. Fresh installations only. #>
[CmdletBinding()]
param(
    [switch]$Preview,
    [switch]$Resume,
    [switch]$ScheduledResume,
    [switch]$CancelResume,
    [switch]$AutoRestart,
    [switch]$NoAutoRestart,
    [ValidateSet('ProPlus','Standard','LibreOffice','None')][string]$Office='ProPlus',
    [ValidateSet('Auto','32','64')][string]$OfficeBits='Auto',
    [switch]$KeepOneDrive,
    [switch]$KeepXbox,
    [switch]$KeepAnimations,
    [switch]$KeepStartup,
    [switch]$KeepBrowserBackground,
    [switch]$RemoveOneDrive,
    [switch]$SkipApps,
    [switch]$SkipOptimization,
    [switch]$SkipCleanup,
    [switch]$SkipUpdates,
    [switch]$UpdatesOnly,
    [switch]$Restore,
    [string]$RestoreFrom,
    [string]$OdtPath,
    [switch]$SkipDrivers,
    [switch]$RemoveTrialOffice,
    [switch]$RemoveBloat,
    [switch]$SkipDefaults,
    [switch]$StartLayout,
    [ValidateSet('Auto','MatchOS','es-es','es-mx')][string]$OfficeLanguage='Auto',
    [switch]$RestoreServices,
    # Nivel de optimizacion, o lista exacta de optimizaciones separadas por comas.
    [ValidateSet('Conservadora','Intermedia','Total')][string]$Level='Intermedia',
    [string]$Tweaks,
    [switch]$ListTweaks,
    # Lista separada por comas para instalar solo algunas aplicaciones.
    [string]$AppList,
    # Uso interno: los agrega el propio script al elevarse o reanudar.
    [string]$LaunchSid,
    [switch]$PauseAtEnd
)
# Catalogo de optimizaciones. Rank: 1 conservadora, 2 intermedia, 3 total.
$script:Helpers=@('tecnofix-predeterminados.ps1','tecnofix-bloatware.ps1','tecnofix-inicio.ps1','tecnofix-onedrive.ps1')
function New-Tweak($Id,$Rank,$Name,$Explain,$Os='',$Reg=@(),$Appx=@()) { [pscustomobject]@{Id=$Id;Rank=$Rank;Name=$Name;Explain=$Explain;Os=$Os;Reg=@($Reg);Appx=@($Appx)} }
function New-Value($Path,$Name,$Value,$Kind='DWord',$Os='') { [pscustomobject]@{Path=$Path;Name=$Name;Value=$Value;Kind=$Kind;Os=$Os} }
$cv='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion'
$cdm="$cv\ContentDeliveryManager"
$sense="$cv\StorageSense\Parameters\StoragePolicy"
$script:Catalog=@(
    New-Tweak 'navegadores' 1 'Navegadores sin segundo plano' 'Edge y Chrome dejan de quedar abiertos al cerrarlos. Libera memoria; el primer arranque del navegador puede tardar un poco mas.'
    New-Tweak 'inicio' 1 'Menos programas al iniciar' 'Teams, Spotify, Discord, Steam y Epic no se abren solos al encender. Se abren cuando los necesites.'
    New-Tweak 'temporales' 1 'Borrar temporales viejos' 'Borra archivos temporales de tu usuario con mas de 48 horas. No se puede deshacer.'
    New-Tweak 'noticias' 1 'Quitar noticias y widgets' 'Desaparecen el clima y las noticias de la barra de tareas. Libera memoria. En ediciones Home puede no tener efecto.' '' @(
        (New-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' 0 'DWord' '10'),
        (New-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0 'DWord' '11'))
    New-Tweak 'sugerencias' 1 'Sin sugerencias ni apps promocionadas' 'Windows deja de instalar apps promocionadas y de mostrar recomendaciones. Son ajustes que Microsoft no documenta: pueden variar segun la version.' '' @(
        (New-Value $cdm 'SilentInstalledAppsEnabled' 0),(New-Value $cdm 'PreInstalledAppsEnabled' 0),(New-Value $cdm 'OemPreInstalledAppsEnabled' 0),
        (New-Value $cdm 'SystemPaneSuggestionsEnabled' 0),(New-Value $cdm 'SoftLandingEnabled' 0),(New-Value $cdm 'SubscribedContent-338388Enabled' 0),
        (New-Value $cdm 'SubscribedContent-338389Enabled' 0),(New-Value $cdm 'SubscribedContent-353694Enabled' 0),(New-Value $cdm 'SubscribedContent-353696Enabled' 0),
        (New-Value 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe' 'BlockedOobeUpdaters' '["MS_Outlook"]' 'String' '10'))
    New-Tweak 'sensor' 1 'Sensor de almacenamiento' 'Cuando falta espacio, Windows borra solo sus temporales. No toca Descargas ni la Papelera.' '' @(
        (New-Value $sense '01' 1),(New-Value $sense '04' 1),(New-Value $sense '08' 0),(New-Value $sense '32' 0),(New-Value $sense '2048' 0))
    New-Tweak 'animaciones' 2 'Sin animaciones ni transparencias' 'Las ventanas abren sin efecto de movimiento y la barra deja de ser transparente. Se siente mas rapido y se ve mas plano.'
    New-Tweak 'xbox' 2 'Desactivar Xbox y grabacion de juegos' 'No se puede grabar juegos ni usar Xbox Live. Los joysticks siguen funcionando.'
    New-Tweak 'onedrive' 2 'Quitar OneDrive y su integracion' 'OneDrive se desinstala y deja de sincronizar. Los archivos del equipo no se borran.'
    New-Tweak 'appsfabrica' 2 'Quitar apps preinstaladas prescindibles' 'Se quitan Noticias, Solitario, Sugerencias, Realidad mixta, Visor 3D, Skype, el acceso a Office, Comentarios, Clipchamp, Power Automate, Teams personal, Outlook nuevo, Correo y Calendario, To Do y la app OneNote de Windows (las notas que no esten sincronizadas se pierden). Se pueden reinstalar desde Microsoft Store.' '' @() @('Microsoft.BingNews','Microsoft.Getstarted','Microsoft.MicrosoftSolitaireCollection','Microsoft.MixedReality.Portal','Microsoft.Microsoft3DViewer','Microsoft.SkypeApp','Microsoft.MicrosoftOfficeHub','Microsoft.WindowsFeedbackHub','Clipchamp.Clipchamp','Microsoft.Office.OneNote','Microsoft.PowerAutomateDesktop','MicrosoftTeams','MSTeams','Microsoft.OutlookForWindows','microsoft.windowscommunicationsapps','Microsoft.Todos')
    New-Tweak 'copilot' 2 'Quitar Copilot' 'El asistente Copilot deja de estar instalado. Se puede volver a instalar desde Microsoft Store.' '' @() @('Microsoft.Copilot')
    New-Tweak 'destacados' 2 'Busqueda sin contenido destacado' 'El buscador de la barra deja de mostrar dibujos y novedades de internet. En ediciones Home puede aplicarse solo en parte.' '' @(
        (New-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB' 0),
        (New-Value "$cv\SearchSettings" 'IsDynamicSearchBoxEnabled' 0))
    New-Tweak 'segundoplano' 3 'Apps de la Store sin segundo plano' 'Las apps de Microsoft Store no trabajan si estan cerradas: Correo, Calendario o mensajeria pueden dejar de avisar. Solo Windows 10.' '10' @(
        (New-Value "$cv\BackgroundAccessApplications" 'GlobalUserDisabled' 1))
    New-Tweak 'efectos' 3 'Quitar sombras y efectos restantes' 'Sin sombras en los iconos y al arrastrar ventanas se ve solo el contorno. Se ve mas simple.' '' @(
        (New-Value "$cv\Explorer\Advanced" 'ListviewShadow' 0),(New-Value "$cv\Explorer\Advanced" 'ListviewAlphaSelect' 0),
        (New-Value 'HKCU:\Control Panel\Desktop' 'DragFullWindows' '0' 'String'))
    New-Tweak 'entrega' 3 'No compartir actualizaciones con otros equipos' 'El equipo no envia ni recibe actualizaciones de otras PC. Ahorra algo de disco y subida; la descarga puede usar mas internet.' '' @(
        (New-Value 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0))
    New-Tweak 'componentes' 3 'Limpiar componentes viejos de Windows' 'Libera espacio de actualizaciones reemplazadas. Puede tardar bastante y no se puede deshacer.'
)
if ($ListTweaks) { return $script:Catalog }
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$script:Percent=0; $script:StageLabel=''; $script:DetailLog=$null; $script:FindingWinGet=$false; $script:ConsoleMode=$null
# Only this bar is drawn; the progress of other cmdlets stays silenced.
function Show-Status([string]$Text) {
    $ProgressPreference='Continue'
    Write-Progress -Activity 'TECNOFIX' -Status $Text -PercentComplete $script:Percent
}
trap {
    Write-Host ('ERROR: '+$_.Exception.Message) -ForegroundColor Red
    if ($PauseAtEnd) { [void](Read-Host 'Enter para cerrar esta ventana') }
    exit 1
}
$script:Results=New-Object 'System.Collections.Generic.List[object]'
$script:Journal=New-Object 'System.Collections.Generic.List[object]'
$script:Winget=$null
$script:JournalPath=$null
$script:Stage=$null
$script:TranscriptStarted=$false
$script:ExitCode=0
$script:NeedReboot=$false
$script:RepeatStage=$false
$script:PauseStage=$false
$script:CurrentStage=''
$script:Pending=@()
$script:NetWaited=$false
$TrialIds=''
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$sid=$identity.User.Value
$principal=New-Object Security.Principal.WindowsPrincipal($identity)
$admin=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
function Quote-Arg([string]$s) { '"' + $s.Replace('"','\"') + '"' }
if ($RestoreFrom) { $Restore=$true }
$script:DefaultApps=@('Google.Chrome','SumatraPDF.SumatraPDF','VideoLAN.VLC','7zip.7zip')
# Installed only when chosen by name; 9NKSQGP7F2NH is WhatsApp in the Microsoft Store.
$script:OptionalApps=@('9NKSQGP7F2NH','Zoom.Zoom','Mozilla.Firefox.es-AR','Adobe.Acrobat.Reader.64-bit','RustDesk.RustDesk')
function Select-Apps([string]$List) {
    if (-not $List) { return $script:DefaultApps }
    $ids=@($List -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $all=$script:DefaultApps+$script:OptionalApps
    $unknown=@($ids | Where-Object { $_ -notin $all })
    if ($unknown.Count) { throw "Aplicacion no reconocida: $($unknown -join ', ')" }
    return @($all | Where-Object { $_ -in $ids })
}
$null=Select-Apps $AppList
$script:TweaksGiven=$PSBoundParameters.ContainsKey('Tweaks')
function Select-Tweaks {
    if (-not $script:TweaksGiven) {
        $rank=@{'Conservadora'=1;'Intermedia'=2;'Total'=3}[$Level]
        return @($script:Catalog | Where-Object { $_.Rank -le $rank } | ForEach-Object Id)
    }
    $ids=@($Tweaks -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $unknown=@($ids | Where-Object { $_ -notin @($script:Catalog | ForEach-Object Id) })
    if ($unknown.Count) { throw "Optimizacion no reconocida: $($unknown -join ', ')" }
    return $ids
}
$null=Select-Tweaks
if ($UpdatesOnly) {
    if ($SkipUpdates -or $Restore) { throw 'UpdatesOnly no se combina con SkipUpdates ni Restore.' }
    $SkipApps=$true; $Office='None'; $SkipOptimization=$true; $SkipCleanup=$true
}
if (-not $Preview -and (-not $admin -or -not [Environment]::Is64BitProcess)) {
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not [Environment]::Is64BitProcess -and [Environment]::Is64BitOperatingSystem) {
        $exe=Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    }
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'Esta version del script requiere Windows x64.' }
    $a=@('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',(Quote-Arg $PSCommandPath))
    foreach ($k in $PSBoundParameters.Keys) {
        $v=$PSBoundParameters[$k]
        if ($v -is [System.Management.Automation.SwitchParameter]) { if ($v.IsPresent) { $a += "-$k" } }
        else { $a += "-$k"; $a += (Quote-Arg ([string]$v)) }
    }
    # Verify the same user after elevation; do not tune another user's HKCU.
    # Environment variables do not cross UAC, so the SID travels as a parameter.
    if (-not $LaunchSid) { $a += '-LaunchSid'; $a += $sid }
    if (-not $PauseAtEnd) { $a += '-PauseAtEnd' }
    try {
        $p=Start-Process -FilePath $exe -ArgumentList ($a -join ' ') -Verb RunAs -Wait -PassThru
        exit $p.ExitCode
    } catch { Write-Host "No se pudo elevar: $_" -ForegroundColor Red; exit 2 }
}
function Result([string]$Name,[string]$State,[string]$Detail='') {
    $script:Results.Add([pscustomobject]@{Paso=$Name;Estado=$State;Detalle=$Detail;Etapa=$script:CurrentStage})
    $color=switch($State){'ERROR'{'Red'} 'AVISO'{'Yellow'} 'OK'{'Green'} default{'Gray'}}
    # Filtered updates can be dozens; they stay in the reports only.
    if ($Name -eq 'WU filtro' -and $State -eq 'OMITIDO') { return }
    Write-Host ("[{0}] {1}: {2}" -f $State,$Name,$Detail) -ForegroundColor $color
}
function Step([string]$Name,[scriptblock]$Action) {
    try { & $Action } catch { Result $Name 'ERROR' $_.Exception.Message }
}
function Snapshot {
    $o=Get-CimInstance Win32_OperatingSystem
    $d=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
    [pscustomobject]@{Fecha=(Get-Date).ToString('o');RAMTotalMiB=[math]::Round($o.TotalVisibleMemorySize/1024);RAMLibreMiB=[math]::Round($o.FreePhysicalMemory/1024);DiscoLibreGiB=[math]::Round($d.FreeSpace/1GB,2)}
}
function Save-Journal {
    $tmp="$script:JournalPath.tmp"
    [pscustomobject]@{Computer=$env:COMPUTERNAME;SID=$sid;Entries=@($script:Journal.ToArray())} | Export-Clixml -LiteralPath $tmp -Depth 8
    Move-Item -LiteralPath $tmp -Destination $script:JournalPath -Force
}
function Add-Journal($Entry) { $script:Journal.Add($Entry); Save-Journal }
function Set-Reg([string]$Path,[string]$Name,$Value,[string]$Kind='DWord') {
    $key=Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    $exists=$false; $old=$null; $oldKind=$null
    if ($key -and $key.GetValueNames() -contains $Name) {
        $exists=$true; $old=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $oldKind=$key.GetValueKind($Name).ToString()
        if ($oldKind -eq $Kind -and [string]$old -ceq [string]$Value) { return }
    }
    Add-Journal ([pscustomobject]@{Type='Registry';Path=$Path;Name=$Name;Exists=$exists;Value=$old;Kind=$oldKind;Applied=$Value})
    if (-not $key) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Kind -Force | Out-Null
}
function Remove-RunValue([string]$Path,[string]$Name) {
    $key=Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $key -or $key.GetValueNames() -notcontains $Name) { return }
    Add-Journal ([pscustomobject]@{Type='Registry';Path=$Path;Name=$Name;Exists=$true;Value=$key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames);Kind=$key.GetValueKind($Name).ToString()})
    Remove-ItemProperty -LiteralPath $Path -Name $Name
}
function Disable-OptionalService([string]$Name) {
    $svc=Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $svc) { Result $Name 'OMITIDO' 'No existe en esta version.'; return }
    $path="HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    $r=Get-ItemProperty -LiteralPath $path
    if ([int]$r.Start -eq 4 -and $svc.Status -eq 'Stopped') { Result $Name 'OK' 'Ya deshabilitado.'; return }
    if ([int]$r.Start -notin @(2,3,4)) { throw "Tipo de inicio inesperado: $Name" }
    Add-Journal ([pscustomobject]@{Type='Service';Name=$Name;Start=[int]$r.Start;DelayedExists=($r.PSObject.Properties.Name -contains 'DelayedAutoStart');Delayed=$r.DelayedAutoStart;Running=($svc.Status -eq 'Running')})
    Set-Service -Name $Name -StartupType Disabled
    if ($svc.Status -ne 'Stopped') { Stop-Service -Name $Name -ErrorAction Stop }
    Result $Name 'OK' 'Deshabilitado.'
}
function Restore-Changes([string]$Path) {
    $data=Import-Clixml -LiteralPath $Path
    if ($data.Computer -ne $env:COMPUTERNAME -or $data.SID -ne $sid) { throw 'El respaldo pertenece a otro equipo o usuario.' }
    $entries=@($data.Entries); [array]::Reverse($entries)
    foreach ($e in $entries) {
        Step "Restaurar $($e.Name)" {
            if ($e.Type -eq 'Registry') {
                if ($e.Path -notmatch '^HK(LM|CU):\\') { throw 'Ruta inesperada.' }
                # Changed by the user after TECNOFIX: the newer choice stays.
                if ($e.PSObject.Properties['Applied']) {
                    $now=Get-Item -LiteralPath $e.Path -ErrorAction SilentlyContinue
                    if ($now -and $now.GetValueNames() -contains $e.Name) {
                        $current=[string]$now.GetValue($e.Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                        if ($current -cne [string]$e.Applied -and -not ($e.Exists -and $current -ceq [string]$e.Value)) {
                            Result "Restaurar $($e.Name)" 'AVISO' 'Se cambio despues de TECNOFIX; se conserva el valor actual.'
                            return
                        }
                    }
                }
                if ($e.Exists) {
                    if (-not (Test-Path -LiteralPath $e.Path)) { New-Item -Path $e.Path -Force | Out-Null }
                    New-ItemProperty -LiteralPath $e.Path -Name $e.Name -Value $e.Value -PropertyType $e.Kind -Force | Out-Null
                } else {
                    $key=Get-Item -LiteralPath $e.Path -ErrorAction SilentlyContinue
                    if ($key -and $key.GetValueNames() -contains $e.Name) { Remove-ItemProperty -LiteralPath $e.Path -Name $e.Name -ErrorAction Stop }
                }
            } elseif ($e.Type -eq 'Service') {
                if ($e.Name -notin @('XblAuthManager','XblGameSave','XboxNetApiSvc','wuauserv','BITS')) { throw 'Servicio no autorizado.' }
                if ($e.Name -in @('wuauserv','BITS') -and [int]$e.Start -eq 4 -and -not $RestoreServices) {
                    Result "Restaurar $($e.Name)" 'AVISO' 'Se deja habilitado para no cortar Windows Update. Para deshabilitarlo usar -RestoreServices.'
                    return
                }
                $mode=switch([int]$e.Start){2{'Automatic'} 3{'Manual'} 4{'Disabled'} default{throw 'Tipo de inicio invalido.'}}
                Set-Service -Name $e.Name -StartupType $mode
                $p="HKLM:\SYSTEM\CurrentControlSet\Services\$($e.Name)"
                if ($e.DelayedExists) { New-ItemProperty -LiteralPath $p -Name DelayedAutoStart -Value ([int]$e.Delayed) -PropertyType DWord -Force | Out-Null }
                else { Remove-ItemProperty -LiteralPath $p -Name DelayedAutoStart -ErrorAction SilentlyContinue }
                if ($e.Running -and $mode -ne 'Disabled') { Start-Service -Name $e.Name }
            } else { throw 'Entrada de respaldo desconocida.' }
            Result "Restaurar $($e.Name)" 'OK'
        }
    }
}
function Test-Internet {
    try {
        $r=Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 10 -MaximumRedirection 0 -ErrorAction Stop
        if ($r.StatusCode -eq 200 -and ([string]$r.Content).Trim() -eq 'Microsoft Connect Test') { return $true }
    } catch {}
    # Some networks block the probe but allow the real services.
    try { Invoke-WebRequest -Uri 'https://www.microsoft.com' -Method Head -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop | Out-Null; return $true }
    catch { return $false }
}
function Wait-Internet {
    if (Test-Internet) { return $true }
    # Wait only once per run; later stages just check again.
    if ($script:NetWaited) { return $false }
    $script:NetWaited=$true
    Write-Host 'SIN INTERNET: conectar cable de red, Wi-Fi o compartir datos del celular por USB. Esperando hasta 5 minutos...' -ForegroundColor Yellow
    for ($i=0; $i -lt 20; $i++) { Start-Sleep -Seconds 15; if (Test-Internet) { return $true } }
    return $false
}
function Get-OfficeLanguageXml {
    $choice=$OfficeLanguage
    if ($choice -eq 'Auto') {
        # MatchOS on a non-Spanish Windows would install Office in that language.
        if ([Globalization.CultureInfo]::InstalledUICulture.Name -like 'es-*') { $choice='MatchOS' } else { $choice='es-es' }
    }
    if ($choice -eq 'MatchOS') { return '<Language ID="MatchOS" Fallback="es-es" />' }
    return ('<Language ID="{0}" />' -f $choice)
}
function Write-Summary {
    try {
        if ($script:KeepActive) { $state='PENDIENTE'; $next='Si pide reiniciar, usar Reiniciar (no Apagar) e iniciar sesion con la misma cuenta. En el menu: Cierre y pendientes (reanudar o cancelar).' }
        elseif ($script:ExitCode -eq 1) { $state='TERMINADO CON ERRORES'; $next='Revisar los errores de abajo y volver a ejecutar lo que falte.' }
        else { $state='TERMINADO'; $next='Revisar avisos, licencias y drivers.' }
        if ($script:KeepActive -and $script:ResumeUntil) { $next+=" Se reanuda sola hasta el $($script:ResumeUntil.ToString('dd/MM')); despues, a mano." }
        $lines=@("TECNOFIX 1.8 - $(Get-Date -Format 'dd/MM/yyyy HH:mm')","Estado: $state (codigo $script:ExitCode)","Proximo paso: $next","Informes: $script:RunDir",'')
        $lines+=@($script:Results | Where-Object { $_.Estado -in @('ERROR','AVISO') } | ForEach-Object { '[{0}] {1}: {2}' -f $_.Estado,$_.Paso,$_.Detalle } | Select-Object -Unique)
        Set-Content -LiteralPath (Join-Path $script:RunDir 'Resumen.txt') -Value $lines -Encoding UTF8
        if ($script:SameUser) { Set-Content -LiteralPath (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'TECNOFIX-resumen.txt') -Value $lines -Encoding UTF8 }
    } catch { Write-Warning "No se pudo escribir el resumen: $($_.Exception.Message)" }
}
function Test-WinGetVersion([string]$Exe) {
    try {
        $v=(& $Exe --version 2>$null | Out-String).Trim()
        $m=[regex]::Match($v,'v?(\d+\.\d+(?:\.\d+)?)')
        if ($LASTEXITCODE -ne 0 -or -not $m.Success) { return $false }
        return ([version]$m.Groups[1].Value -ge [version]'1.8')
    } catch { return $false }
}
# Do not name this Get-WinGet: PowerShell runs Get-X for an unknown command X,
# so any bare "winget" call would re-enter this function without end.
function Find-TecnofixWinGet {
    if ($script:FindingWinGet) { throw 'WinGet: llamada recursiva.' }
    $script:FindingWinGet=$true
    try {
    $c=Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($c -and (Test-WinGetVersion $c.Source)) { return $c.Source }
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
        $c=Get-Command winget.exe -ErrorAction SilentlyContinue
        if ($c -and (Test-WinGetVersion $c.Source)) { return $c.Source }
    } catch { Write-Host "Registro App Installer: $($_.Exception.Message)" }
    Write-Host 'Instalando/reparando WinGet desde el modulo oficial Microsoft.WinGet.Client...'
    if (-not (Get-Module -ListAvailable Microsoft.WinGet.Client)) {
        if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) { Install-PackageProvider -Name NuGet -Force | Out-Null }
        Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Scope CurrentUser -Force -AllowClobber
    }
    Import-Module Microsoft.WinGet.Client -ErrorAction Stop
    try { Repair-WinGetPackageManager -AllUsers -ErrorAction Stop *>&1 | Out-File -LiteralPath $script:DetailLog -Append -Encoding utf8 }
    catch { Write-Host "Reparacion de WinGet: $($_.Exception.Message)" }
    $c=Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($c -and (Test-WinGetVersion $c.Source)) { return $c.Source }
    $pkg=Get-AppxPackage -Name Microsoft.DesktopAppInstaller | Sort-Object Version -Descending | Select-Object -First 1
    if ($pkg) {
        $w=Join-Path $pkg.InstallLocation 'winget.exe'
        if ((Test-Path -LiteralPath $w) -and (Test-WinGetVersion $w)) { return $w }
    }
    throw 'WinGet no disponible. Actualizar App Installer desde Microsoft Store y volver a ejecutar.'
    } finally { $script:FindingWinGet=$false }
}
function Invoke-WinGet([string[]]$Arguments) {
    if (-not $script:Winget) { throw 'WinGet no disponible.' }
    $ErrorActionPreference='Continue'
    ">>> winget $($Arguments -join ' ')" | Out-File -LiteralPath $script:DetailLog -Append -Encoding utf8
    & $script:Winget @Arguments 2>&1 | Out-File -LiteralPath $script:DetailLog -Append -Encoding utf8
    $LASTEXITCODE
}
# Google replaces Chrome in place, so the WinGet manifest hash is often stale. WinGet rightly
# refuses it; the official MSI is used instead and accepted only with a valid Google signature.
function Install-ChromeDirect {
    $file=Join-Path $script:Stage 'chrome-enterprise64.msi'
    Invoke-WebRequest -Uri 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' -UseBasicParsing -OutFile $file -TimeoutSec 900
    $sig=Get-AuthenticodeSignature -LiteralPath $file
    if ($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or $sig.SignerCertificate.Subject -notmatch '(^|,\s*)O=Google LLC(,|$)') { throw "Firma de Google no valida ($($sig.Status)): $($sig.SignerCertificate.Subject)" }
    $p=Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList ('/i '+(Quote-Arg $file)+' /qn /norestart') -Wait -PassThru
    if ($p.ExitCode -in @(3010,1641)) { $script:NeedReboot=$true; Result 'Google.Chrome' 'AVISO' 'Instalado con el MSI oficial de Google; requiere reinicio.'; return }
    if ($p.ExitCode -ne 0) { throw "MSI de Google Chrome devolvio $($p.ExitCode)." }
    Result 'Google.Chrome' 'OK' 'Instalado con el MSI oficial de Google (firma verificada).'
}
# RustDesk is not in WinGet: the official GitHub release, checked against its published hash and signature.
function Install-RustDesk {
    $processor=if ($env:PROCESSOR_ARCHITEW6432) {$env:PROCESSOR_ARCHITEW6432} else {$env:PROCESSOR_ARCHITECTURE}
    $arch=switch ($processor) { 'AMD64' {'x86_64'} 'ARM64' {'aarch64'} default {''} }
    if (-not $arch) { Result 'RustDesk' 'OMITIDO' 'No hay instalador MSI para Windows de 32 bits.'; return }
    $release=Invoke-RestMethod -Uri 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest' -UseBasicParsing -TimeoutSec 60
    $asset=$release.assets | Where-Object { $_.name -match ('^rustdesk-[0-9.]+-'+$arch+'\.msi$') } | Select-Object -First 1
    if (-not $asset -or [string]$asset.browser_download_url -notlike 'https://github.com/rustdesk/rustdesk/releases/download/*' -or [string]$asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'La publicacion oficial de RustDesk no trae un instalador verificable.' }
    $expected=$Matches[1]
    $file=Join-Path $script:Stage 'rustdesk.msi'
    Invoke-WebRequest -Uri $asset.browser_download_url -UseBasicParsing -OutFile $file -TimeoutSec 900
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected) { throw 'La descarga de RustDesk no coincide con la huella publicada.' }
    $sig=Get-AuthenticodeSignature -LiteralPath $file
    if ($sig.Status -ne 'Valid') { throw "La firma del instalador de RustDesk no es valida ($($sig.Status))." }
    $p=Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList ('/i '+(Quote-Arg $file)+' /qn /norestart') -Wait -PassThru
    if ($p.ExitCode -in @(3010,1641)) { $script:NeedReboot=$true; Result 'RustDesk' 'AVISO' 'Instalado; requiere reinicio.'; return }
    if ($p.ExitCode -ne 0) { throw "El instalador de RustDesk devolvio $($p.ExitCode)." }
    Result 'RustDesk' 'OK' "Instalado como servicio (firmado por $($sig.SignerCertificate.Subject))."
}
function Install-App([string]$Id) {
    if ($Id -eq 'RustDesk.RustDesk') { Install-RustDesk; return }
    $package=$Id; $source='winget'; $label=$Id
    if ($Id -eq '9NKSQGP7F2NH') {
        $source='msstore'; $label='WhatsApp'
        # Store apps install for the account that runs this.
        if (-not $script:SameUser) { Result $label 'OMITIDO' 'Sesion distinta: instalar desde Microsoft Store con la cuenta del cliente.'; return }
    }
    if ($Id -eq 'Adobe.Acrobat.Reader.64-bit' -and -not [Environment]::Is64BitOperatingSystem) { $package='Adobe.Acrobat.Reader.32-bit' }
    for ($wait=0; $wait -le 5; $wait++) {
        $code=Invoke-WinGet @('install','--id',$package,'--exact','--source',$source,'--silent','--accept-package-agreements','--accept-source-agreements','--disable-interactivity')
        # -1978334974: another installation is running; common right after first setup.
        if ($code -ne -1978334974 -or $wait -eq 5) { break }
        Write-Host 'Otra instalacion en curso; se espera 60 segundos...' -ForegroundColor Yellow
        Start-Sleep -Seconds 60
    }
    if ($code -eq 0) { Result $label 'OK' 'WinGet finalizo correctamente.' }
    elseif ($code -in @(-1978335189,-1978335135)) { Result $label 'OK' 'Ya estaba instalado y sin actualizacion aplicable.' }
    elseif ($code -in @(3010,1641,-1978334967,-1978334965)) { $script:NeedReboot=$true; Result $label 'AVISO' 'Instalado; requiere reinicio.' }
    elseif ($code -eq -1978334966) { $script:NeedReboot=$true; $script:RepeatStage=$true; Result $label 'AVISO' 'Reinicio antes de continuar la instalacion.' }
    elseif ($code -eq -1978334963) { Result $label 'OK' 'Ya estaba instalado.' }
    elseif ($Id -eq 'Google.Chrome') { Write-Host "WinGet devolvio $code; se usa el instalador oficial de Google..." -ForegroundColor Yellow; Install-ChromeDirect }
    elseif ($code -eq -1978335215) { throw 'El instalador no coincide con el catalogo de WinGet (publicacion reciente). Se reintenta luego o instalar a mano.' }
    else { throw "WinGet devolvio $code. Ver Detalle.log en la carpeta del informe." }
}
function Assert-MicrosoftSigned([string]$File) {
    $sig=Get-AuthenticodeSignature -LiteralPath $File
    if ($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or $sig.SignerCertificate.Subject -notmatch '(^|,\s*)O=Microsoft Corporation(,|$)') { throw "Firma Microsoft no valida: $File ($($sig.Status))." }
}
function Get-ODT([string]$Folder) {
    if ($OdtPath) { $exe=(Resolve-Path -LiteralPath $OdtPath).Path; Assert-MicrosoftSigned $exe; return $exe }
    $file=Join-Path $Folder 'odt.exe'
    # Get a fresh URL from the official Download Center; fallback to the exact WinGet manifest.
    foreach ($url in @('https://www.microsoft.com/en-us/download/details.aspx?id=49117','https://www.microsoft.com/en-us/download/confirmation.aspx?id=49117')) {
        try {
            $page=Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 45
            $html=[Net.WebUtility]::HtmlDecode($page.Content).Replace('\/','/')
            $m=[regex]::Match($html,'https://download\.microsoft\.com/download/[A-Za-z0-9_./%-]+/officedeploymenttool_[0-9-]+\.exe','IgnoreCase')
            if ($m.Success) {
                Invoke-WebRequest -Uri $m.Value -UseBasicParsing -OutFile $file -TimeoutSec 180
                Assert-MicrosoftSigned $file
                return $file
            }
        } catch { Write-Host "ODT Download Center: $($_.Exception.Message)" }
    }
    if ($script:Winget) {
        $dir=Join-Path $Folder 'winget-odt'; New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $code=Invoke-WinGet @('download','--id','Microsoft.OfficeDeploymentTool','--exact','--source','winget','--download-directory',$dir,'--accept-package-agreements','--accept-source-agreements','--disable-interactivity')
        if ($code -eq 0) {
            $candidates=@(Get-ChildItem -LiteralPath $dir -Filter '*.exe' -Recurse -File)
            $exe=$candidates | Where-Object {$_.Name -match 'Office[ _-]*Deployment[ _-]*Tool'} | Select-Object -First 1
            if (-not $exe -and $candidates.Count -eq 1) { $exe=$candidates[0] }
            if ($exe) { Assert-MicrosoftSigned $exe.FullName; return $exe.FullName }
        }
    }
    throw 'No se pudo obtener ODT firmado. Descargarlo desde microsoft.com/download/details.aspx?id=49117 y usar -OdtPath.'
}
function Install-Office([int]$RamGiB) {
    if ($Office -eq 'None') { Result 'Office' 'OMITIDO' 'Seleccion None.'; return }
    if ($Office -eq 'LibreOffice') { Install-App 'TheDocumentFoundation.LibreOffice'; return }
    $prod=if ($Office -eq 'Standard') {'Standard2024Volume'} else {'ProPlus2024Volume'}
    $cfgPath='HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
    $current=Get-ItemProperty -LiteralPath $cfgPath -ErrorAction SilentlyContinue
    $officeExisting=@(Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object {$_.DisplayName -match '^Microsoft (Office|365|Word|Excel|PowerPoint|Access|Outlook|Publisher|Visio|Project)\b' -and $_.DisplayName -notmatch 'Update|Language|MUI|Proof|Add-in|Hub'})
    $trial=@($TrialIds -split ',' | Where-Object {$_})
    $installedIds=@([string]$current.ProductReleaseIds -split ',' | Where-Object {$_})
    $removeTrial=$false
    if ($RemoveTrialOffice -and $trial.Count -and -not $script:State.TrialRemoved -and $installedIds.Count) {
        # Remove All is only used when every installed product was confirmed by the technician.
        if (@($installedIds | Where-Object {$_ -notin $trial}).Count) { Result 'Office de fabrica' 'AVISO' 'Hay productos no confirmados; no se quita nada.' }
        else { $removeTrial=$true }
    }
    $previous=($installedIds.Count -or $officeExisting.Count)
    if ($script:State.TrialRemoved -and -not $installedIds.Count) { $previous=$false }
    if ($previous -and -not $removeTrial) {
        if ($script:State.OfficeStarted) {
            # An interrupted install of ours: keep it if complete, otherwise run ODT again.
            $roots=@("$env:ProgramFiles\Microsoft Office\root\Office16"); if (${env:ProgramFiles(x86)}) { $roots += "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16" }
            $missing=@(foreach ($appExe in @('WINWORD.EXE','EXCEL.EXE','POWERPNT.EXE')) { if (-not ($roots | Where-Object { Test-Path -LiteralPath (Join-Path $_ $appExe) })) { $appExe } })
            if ($installedIds -contains $prod -and -not $missing.Count) { Result 'Office' 'AVISO' 'Producto esperado y tres ejecutables presentes tras reanudar. Verificar apertura, arquitectura y licencia.'; return }
        } else {
        $roots=@("$env:ProgramFiles\Microsoft Office\root\Office16"); if (${env:ProgramFiles(x86)}) { $roots += "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16" }
        $missing=@(foreach ($appExe in @('WINWORD.EXE','EXCEL.EXE','POWERPNT.EXE')) { if (-not ($roots | Where-Object { Test-Path -LiteralPath (Join-Path $_ $appExe) })) { $appExe } })
        if ($installedIds -contains $prod -and -not $missing.Count) { Result 'Office' 'OK' "Ya esta instalado $prod. La activacion con licencia se comprueba aparte."; return }
        Result 'Office' 'AVISO' "Se encontro Office previo ($($current.ProductReleaseIds)). No se reemplaza ni se altera la licencia. Revisar manualmente."
        return
        }
    }
    $bits=if ($OfficeBits -eq 'Auto') { '64' } else {$OfficeBits}
    $disk=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'"
    if ($RamGiB -lt 4) { throw 'Menos de 4 GiB de RAM instalada: no se cumple el minimo de Office LTSC 2024.' }
    if ($disk.FreeSpace -lt 10GB) { throw 'Menos de 10 GiB libres: no se inicia Office.' }
    $dir=Join-Path $script:Stage ('Office-'+[guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $odt=Get-ODT $dir
    $extract=Join-Path $dir 'extract'; New-Item -ItemType Directory -Path $extract -Force | Out-Null
    $p=Start-Process -FilePath $odt -ArgumentList ("/quiet /extract:"+(Quote-Arg $extract)) -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "Extraccion ODT: $($p.ExitCode)" }
    $setup=Join-Path $extract 'setup.exe'; Assert-MicrosoftSigned $setup
    if ($removeTrial) {
        $removeFile=Join-Path $script:RunDir 'Office-remove.xml'
        Set-Content -LiteralPath $removeFile -Value '<Configuration><Remove All="TRUE" /><Display Level="None" AcceptEULA="TRUE" /></Configuration>' -Encoding UTF8
        Write-Host "Quitando Office de fabrica: $($installedIds -join ', ')..."
        $p=Start-Process -FilePath $setup -ArgumentList ('/configure '+(Quote-Arg $removeFile)) -Wait -PassThru
        if ($p.ExitCode -notin @(0,3010,1641)) { throw "ODT no pudo quitar Office de fabrica: $($p.ExitCode)" }
        $script:State.TrialRemoved=$true; $script:NeedReboot=$true; $script:RepeatStage=$true
        Result 'Office de fabrica' 'AVISO' 'Quitado. Office LTSC se instala despues de reiniciar.'
        return
    }
    $language=Get-OfficeLanguageXml
    $xml=@"
<Configuration>
  <Add OfficeClientEdition="$bits" Channel="PerpetualVL2024">
    <Product ID="$prod">
      $language
      <ExcludeApp ID="Access" />
      <ExcludeApp ID="Groove" />
      <ExcludeApp ID="Lync" />
      <ExcludeApp ID="OneDrive" />
      <ExcludeApp ID="OneNote" />
      <ExcludeApp ID="Outlook" />
      <ExcludeApp ID="OutlookForWindows" />
      <ExcludeApp ID="Publisher" />
      <ExcludeApp ID="Teams" />
    </Product>
  </Add>
  <Updates Enabled="TRUE" Channel="PerpetualVL2024" />
  <Display Level="Full" AcceptEULA="TRUE" />
  <Property Name="AUTOACTIVATE" Value="0" />
</Configuration>
"@
    $xmlFile=Join-Path $script:RunDir 'Office-configuration.xml'; Set-Content -LiteralPath $xmlFile -Value $xml -Encoding UTF8
    # No SourcePath or Version: ODT obtains the latest available build from Microsoft's CDN.
    Write-Host "Office LTSC 2024 $Office $bits bits: descarga e instalacion desde CDN oficial..."
    Write-Host 'Office muestra su propia ventana de progreso. Al terminar (o si da error) pulsar CERRAR para que el script continue.' -ForegroundColor Yellow
    $script:State.OfficeStarted=$true; Save-State
    $p=Start-Process -FilePath $setup -ArgumentList ('/configure '+(Quote-Arg $xmlFile)) -Wait -PassThru
    if ($p.ExitCode -in @(3010,1641)) { $script:NeedReboot=$true; $script:RepeatStage=$true; Result 'Office' 'AVISO' 'ODT solicita reinicio; verificar despues.'; return }
    if ($p.ExitCode -ne 0) { throw "ODT /configure devolvio $($p.ExitCode). No se confirma instalacion." }
    $current=Get-ItemProperty -LiteralPath $cfgPath -ErrorAction SilentlyContinue
    if (($current.ProductReleaseIds -split ',') -notcontains $prod) { throw 'ODT termino, pero no aparece el producto esperado en ClickToRun.' }
    $roots=@("$env:ProgramFiles\Microsoft Office\root\Office16")
    if (${env:ProgramFiles(x86)}) { $roots += "${env:ProgramFiles(x86)}\Microsoft Office\root\Office16" }
    foreach ($appExe in @('WINWORD.EXE','EXCEL.EXE','POWERPNT.EXE')) {
        $paths=@($roots | ForEach-Object { Join-Path $_ $appExe })
        if (-not ($paths | Where-Object {Test-Path -LiteralPath $_})) { throw "No se encontro $appExe tras instalar." }
    }
    Result 'Office LTSC 2024' 'OK' "Producto $prod, version $($current.VersionToReport), arquitectura $bits. Activacion con licencia valida pendiente."
}
# Returns why OneDrive must stay, or '' to remove it. Nothing is changed by this check.
function Get-OneDriveBlocker($Roots) {
    if (-not $script:SameUser) { return 'la sesion se elevo con otra cuenta' }
    $profiles=@(Get-CimInstance Win32_UserProfile | Where-Object {-not $_.Special -and $_.SID -ne $sid -and $_.LocalPath -and $_.LocalPath -notmatch '\\defaultuser\d*$' -and (Test-Path -LiteralPath $_.LocalPath)})
    if ($profiles.Count) { return "hay otro perfil de usuario ($($profiles[0].LocalPath))" }
    if (Test-WorkAccount) { return 'hay una cuenta de trabajo o escuela vinculada' }
    $unknown=@(Get-RedirectedFolders $Roots | Where-Object { -not $_.Local })
    if ($unknown.Count) { return "hay una carpeta de Windows que no se reconoce en OneDrive ($($unknown[0].Source))" }
    return ''
}
function Remove-OneDrive {
    . (Join-Path $PSScriptRoot 'tecnofix-onedrive.ps1')
    $roots=@(Get-OneDriveRoots)
    $blocker=Get-OneDriveBlocker $roots
    if ($blocker) { Result 'OneDrive' 'AVISO' "Conservado porque $blocker."; return }
    $cloud=@(Get-CloudFiles $roots)
    if ($cloud.Count) {
        $size=($cloud | Measure-Object Length -Sum).Sum
        $free=(New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($env:USERPROFILE))).AvailableFreeSpace
        if ($free -lt $size+2GB) { Result 'OneDrive' 'AVISO' ("Conservado: faltan {0:N1} GB por descargar y no hay espacio suficiente." -f ($size/1GB)); return }
        if (-not (Get-Process -Name OneDrive -ErrorAction SilentlyContinue)) { Result 'OneDrive' 'AVISO' "Conservado: hay $($cloud.Count) archivos solo en la nube. Abrir OneDrive con su cuenta y volver a ejecutar."; return }
        Show-Status "Descargando $($cloud.Count) archivos de OneDrive"
        $left=Wait-CloudDownload $roots
        if ($left) { Result 'OneDrive' 'AVISO' "Conservado sin cambios: quedaron $left archivos sin descargar. Revisar Internet y volver a ejecutar."; return }
        Result 'OneDrive descarga' 'OK' "$($cloud.Count) archivos descargados."
    }
    $linked=[bool]@(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue).Count
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1
    $run='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    Remove-RunValue $run 'OneDrive'; Remove-RunValue $run 'OneDriveSetup'
    $od=Get-Process -Name OneDrive -ErrorAction SilentlyContinue
    if ($od) { Stop-Process -Id $od.Id -ErrorAction Stop; Start-Sleep -Seconds 3 }
    # Files are moved only with OneDrive gone: a move it could see would delete them in the cloud.
    if (-not (Uninstall-OneDrive)) { Result 'OneDrive' 'AVISO' 'No se movio ningun archivo porque OneDrive no se pudo desinstalar.'; return }
    if (Get-Process -Name OneDrive -ErrorAction SilentlyContinue) { Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Seconds 3 }
    $files=Restore-LocalFiles $roots
    $note=if ($linked) {' Los cambios recientes pueden no haber llegado a la nube; la copia del equipo es la completa.'} else {''}
    if ($files.Problems.Count) { Result 'OneDrive archivos' 'AVISO' ((($files.Done+$files.Problems) -join '; ')+'.'+$note) }
    else { Result 'OneDrive archivos' $(if ($linked -and $files.Done.Count) {'AVISO'} else {'OK'}) ($(if ($files.Done.Count) {($files.Done -join '; ')+'.'} else {'No habia archivos que traer.'})+$note) }
    # The account stays configured after uninstalling; without it nothing resumes if OneDrive is installed again.
    foreach ($account in @(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $account.PSPath -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-OneDriveIntegration
    Result 'OneDrive' 'OK' 'Desactivado y desvinculado de este equipo.'
}
function Get-OneDriveUninstallers {
    $found=@(foreach ($key in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe')) {
        $text=[string](Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).UninstallString
        if ($text -match '^\s*"?(.*?OneDriveSetup\.exe)"?\s*(.*)$') { [pscustomobject]@{Exe=$Matches[1];Args=$Matches[2].Trim()} }
    })
    $found
}
function Uninstall-OneDrive {
    $list=@(Get-OneDriveUninstallers)
    if (-not $list.Count) {
        # Nothing registered: the copy shipped with Windows can still remove a pending install.
        $list=@(foreach ($folder in @('SysWOW64','System32')) { $exe=Join-Path $env:SystemRoot "$folder\OneDriveSetup.exe"; if (Test-Path -LiteralPath $exe) { [pscustomobject]@{Exe=$exe;Args='/uninstall'} } }) | Select-Object -First 1
    }
    if (-not $list) { Result 'OneDrive desinstalacion' 'OK' 'No hay ninguna instalacion de OneDrive.'; return $true }
    foreach ($item in $list) {
        # The per-user entry is writable without elevation: run only a Microsoft-signed file, with our arguments.
        Assert-MicrosoftSigned $item.Exe
        $arguments=if ($item.Args -match '(?i)/allusers') {'/uninstall /allusers'} else {'/uninstall'}
        $p=Start-Process -FilePath $item.Exe -ArgumentList $arguments -PassThru
        if (-not $p.WaitForExit(300000)) { Result 'OneDrive desinstalacion' 'AVISO' 'El desinstalador no termino en 5 minutos; comprobar en Aplicaciones instaladas.'; return $false }
    }
    # The exit code is unreliable; what counts is whether it is still registered.
    Start-Sleep -Seconds 10
    if (@(Get-OneDriveUninstallers).Count) { Result 'OneDrive desinstalacion' 'AVISO' 'Sigue registrado; desinstalar desde Aplicaciones instaladas.'; return $false }
    Result 'OneDrive desinstalacion' 'OK' 'Desinstalado. No se borraron archivos del usuario.'
    return $true
}
function Invoke-RegTool([string[]]$Arguments) {
    $ErrorActionPreference='Continue'
    & (Join-Path $env:SystemRoot 'System32\reg.exe') @Arguments 2>&1 | Out-Null
    $LASTEXITCODE
}
# Removes every hook OneDrive leaves in Windows. Files are moved back, never deleted or overwritten.
function Remove-OneDriveIntegration {
    $done=@(); $problems=@()
    try {
        foreach ($path in @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')) {
            Remove-RunValue $path 'OneDrive'; Remove-RunValue $path 'OneDriveSetup'
        }
        $clsid='{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
        foreach ($path in @("HKCU:\Software\Classes\CLSID\$clsid","HKLM:\SOFTWARE\Classes\CLSID\$clsid","HKLM:\SOFTWARE\Classes\Wow6432Node\CLSID\$clsid")) {
            if (Test-Path -LiteralPath $path) { Set-Reg $path 'System.IsPinnedToNameSpaceTree' 0; $done+='quitado del panel del Explorador' }
        }
    } catch { $problems+="registro: $($_.Exception.Message)" }
    try {
        foreach ($task in @(Get-ScheduledTask -TaskName 'OneDrive*' -ErrorAction SilentlyContinue)) { $task | Unregister-ScheduledTask -Confirm:$false; $done+="tarea $($task.TaskName) eliminada" }
    } catch { $problems+="tareas: $($_.Exception.Message)" }
    try {
        # The default profile reinstalls OneDrive for every new account.
        $hive=Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
        if ((Invoke-RegTool @('load','HKU\TECNOFIX_DEF',$hive)) -ne 0) { $problems+='no se pudo abrir el perfil Default' }
        else {
            try {
                $run='HKU\TECNOFIX_DEF\Software\Microsoft\Windows\CurrentVersion\Run'
                if ((Invoke-RegTool @('query',$run,'/v','OneDriveSetup')) -eq 0) {
                    if ((Invoke-RegTool @('delete',$run,'/v','OneDriveSetup','/f')) -eq 0) { $done+='no se instalara en cuentas nuevas' }
                    else { $problems+='no se pudo quitar de las cuentas nuevas' }
                }
            } finally { if ((Invoke-RegTool @('unload','HKU\TECNOFIX_DEF')) -ne 0) { $problems+='el perfil Default quedo cargado; reiniciar' } }
        }
    } catch { $problems+="cuentas nuevas: $($_.Exception.Message)" }
    $text=if ($done.Count) { ($done | Select-Object -Unique) -join '; ' } else { 'sin restos que quitar' }
    if ($problems.Count) { Result 'OneDrive integracion' 'AVISO' ("$text. Revisar: "+($problems -join '; ')) }
    else { Result 'OneDrive integracion' 'OK' "$text." }
}
function Optimize-System {
    if (-not $KeepBrowserBackground) {
    Step 'Edge segundo plano' {
        $p='HKLM:\SOFTWARE\Policies\Microsoft\Edge'
        Set-Reg $p 'StartupBoostEnabled' 0; Set-Reg $p 'BackgroundModeEnabled' 0
        Result 'Edge segundo plano' 'OK' 'Conserva navegador, Edge Update y WebView2.'
    }
    Step 'Chrome segundo plano' {
        Set-Reg 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0
        Result 'Chrome segundo plano' 'OK' 'No se desactiva Google Update.'
    }
    } else { Result 'Navegadores' 'OMITIDO' 'Se conserva el segundo plano.' }
    if (-not $KeepXbox) {
        foreach ($s in @('XblAuthManager','XblGameSave','XboxNetApiSvc')) { Step $s { Disable-OptionalService $s } }
        Step 'Captura de juegos' {
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
            if ($script:SameUser) {
                Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
                Set-Reg 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
            }
            Result 'Captura de juegos' 'OK' 'Xbox accesorios y Bluetooth se conservan; Xbox Live y grabacion no disponibles.'
        }
    } else { Result 'Xbox' 'OMITIDO' 'Se conservan servicios y captura.' }
    if ($script:SameUser -and -not $KeepAnimations) {
        Step 'Interfaz' {
            Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
            Set-Reg 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
            Set-Reg 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
            Result 'Interfaz' 'OK' 'Reduce animaciones/transparencia; conserva miniaturas y suavizado de fuentes.'
        }
    } else { Result 'Interfaz' 'OMITIDO' 'Preferencia o sesion distinta.' }
    Step 'Memoria virtual' {
        $c=Get-CimInstance Win32_ComputerSystem
        if ($c.AutomaticManagedPagefile) { Result 'Memoria virtual' 'OK' 'Administrada por Windows.' }
        else { Result 'Memoria virtual' 'AVISO' 'Configuracion manual detectada. Revisar sysdm.cpl; no se sobrescribe.' }
    }
    if ($script:SameUser -and -not $KeepStartup) {
        Step 'Inicio de aplicaciones conocidas' {
            # Only explicit Run entries whose command also matches the expected application.
            # No blanket disabling of startup tasks, hardware utilities or updates.
            $known=@{
                'com.squirrel.Teams.Teams'='Teams\.exe|ms-teams\.exe|Teams.*Update\.exe';
                'Teams'='Teams\.exe|ms-teams\.exe|Teams.*Update\.exe';
                'Spotify'='Spotify\.exe'; 'Discord'='Discord\.exe|Discord.*Update\.exe';
                'Steam'='steam\.exe'; 'EpicGamesLauncher'='EpicGamesLauncher\.exe'
            }
            $run='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
            $key=Get-Item -LiteralPath $run -ErrorAction SilentlyContinue
            $removed=@()
            if ($key) {
                foreach ($n in $key.GetValueNames()) {
                    if ($known.ContainsKey($n) -and ([string]$key.GetValue($n)) -match $known[$n]) {
                        Remove-RunValue $run $n; $removed += $n
                    }
                }
            }
            Result 'Inicio de aplicaciones conocidas' 'OK' ("Entradas retiradas: " + $(if ($removed.Count) {$removed -join ', '} else {'ninguna'}))
        }
    }
    Step 'Inventario de inicio' {
        $startup=@(Get-CimInstance Win32_StartupCommand | Select-Object Name,Command,Location,User)
        $startup | Export-Csv -LiteralPath (Join-Path $script:RunDir 'Inicio.csv') -NoTypeInformation -Encoding UTF8
        Result 'Inventario de inicio' 'OK' 'Inicio.csv: revisar otros programas individualmente; no se deshabilitan drivers ni actualizadores.'
    }
}
function Invoke-Dism([string[]]$Arguments) {
    $ErrorActionPreference='Continue'
    & (Join-Path $env:SystemRoot 'System32\Dism.exe') @Arguments 2>&1 | Out-File -LiteralPath $script:DetailLog -Append -Encoding utf8
    $LASTEXITCODE
}
function Invoke-Tweaks([int]$Build) {
    $selected=@($Tweaks -split ',' | Where-Object { $_ })
    $system=if ($Build -ge 22000) {'11'} else {'10'}
    foreach ($tweak in $script:Catalog) {
        if ($selected -notcontains $tweak.Id -or -not ($tweak.Reg.Count -or $tweak.Appx.Count -or $tweak.Id -eq 'componentes')) { continue }
        if ($tweak.Os -and $tweak.Os -ne $system) { Result $tweak.Name 'OMITIDO' "No corresponde a Windows $system."; continue }
        Step $tweak.Name {
            if ($tweak.Id -eq 'componentes') {
                Show-Status 'Limpiando componentes de Windows (puede tardar)'
                $code=Invoke-Dism @('/Online','/Cleanup-Image','/StartComponentCleanup','/NoRestart')
                if ($code -eq 3010) { $script:NeedReboot=$true }
                if ($code -in @(0,3010)) { Result $tweak.Name 'OK' 'Limpieza terminada.' } else { Result $tweak.Name 'AVISO' "DISM devolvio $code." }
                return
            }
            foreach ($value in $tweak.Reg) {
                if ($value.Os -and $value.Os -ne $system) { continue }
                if ($value.Path -like 'HKCU:*' -and -not $script:SameUser) { continue }
                Set-Reg $value.Path $value.Name $value.Value $value.Kind
            }
            $removed=0; $failed=@()
            foreach ($name in $tweak.Appx) {
                try { $packages=@(Get-AppxPackage -Name $name -ErrorAction Stop | Where-Object { -not $_.NonRemovable }) } catch { $failed+=$name; continue }
                foreach ($package in $packages) { try { Remove-AppxPackage -Package $package.PackageFullName -ErrorAction Stop; $removed++ } catch { $failed+=$name } }
                # Also for new accounts, so updates do not bring it back.
                try { Get-AppxProvisionedPackage -Online -ErrorAction Stop | Where-Object DisplayName -eq $name | ForEach-Object { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null } } catch { $failed+=$name }
            }
            if ($failed.Count) { Result $tweak.Name 'AVISO' "$removed quitadas; no se pudo quitar: $($failed -join ', ')"; return }
            if ($tweak.Appx.Count) { Result $tweak.Name 'OK' "$removed aplicaciones quitadas de este usuario." } else { Result $tweak.Name 'OK' 'Aplicado.' }
        }
    }
}
function Remove-Bloat {
    $script=Join-Path $PSScriptRoot 'tecnofix-bloatware.ps1'
    if (-not (Test-Path -LiteralPath $script)) { Result 'Programas preinstalados' 'AVISO' 'Falta tecnofix-bloatware.ps1.'; return }
    if (-not $script:SameUser) { Result 'Programas preinstalados' 'OMITIDO' 'Sesion distinta.'; return }
    Show-Status 'Quitando programas preinstalados'
    $items=@(& $script -Auto -PassThru)
    if (-not $items.Count) { Result 'Programas preinstalados' 'OK' 'No se encontro nada para quitar.'; return }
    foreach ($item in $items) {
        if ($item.State -like '*requiere reiniciar*') { $script:NeedReboot=$true }
        Result "Quitar $($item.Name)" $(if ($item.State -like 'quitado*') {'OK'} else {'AVISO'}) $item.State
    }
}
function Set-StartMenu {
    $script=Join-Path $PSScriptRoot 'tecnofix-inicio.ps1'
    if (-not (Test-Path -LiteralPath $script)) { Result 'Menu Inicio' 'AVISO' 'Falta tecnofix-inicio.ps1.'; return }
    if (-not $script:SameUser) { Result 'Menu Inicio' 'OMITIDO' 'Sesion distinta.'; return }
    $done=& $script -PassThru
    Result 'Menu Inicio' $done.State $done.Detail
}
function Install-Defaults {
    $script=Join-Path $PSScriptRoot 'tecnofix-predeterminados.ps1'
    if (-not (Test-Path -LiteralPath $script)) { Result 'Predeterminados' 'AVISO' 'Falta tecnofix-predeterminados.ps1.'; return }
    if (-not $script:SameUser) { Result 'Predeterminados' 'OMITIDO' 'Sesion distinta.'; return }
    $core=@(Select-Apps $AppList | Where-Object { $_ -in $script:DefaultApps })
    if (-not $core.Count) { Result 'Predeterminados' 'OMITIDO' 'Los programas elegidos no cambian predeterminados.'; return }
    $report=& $script -PassThru -Apps ($core -join ',')
    if (-not @($report.Items).Count) { Result 'Predeterminados' 'AVISO' 'No se encontro ningun programa instalado para asignar (menu Programas > Programas predeterminados).'; return }
    foreach ($group in ($report.Items | Group-Object App)) {
        $pending=@($group.Group | Where-Object { -not $_.Ok } | ForEach-Object Type)
        if ($pending.Count) { Result "Predeterminado $($group.Name)" 'AVISO' "Elegir a mano (menu Programas > Programas predeterminados): $($pending -join ' ')" }
        else { Result "Predeterminado $($group.Name)" 'OK' 'Abre todos sus tipos de archivo.' }
    }
}
function Clean-OldTemp([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return 0L }
    $root=Get-Item -LiteralPath $Path -Force
    if ($root.Attributes -band [IO.FileAttributes]::ReparsePoint) { return 0L }
    $cut=(Get-Date).AddHours(-48); $bytes=0L
    $stack=New-Object 'System.Collections.Generic.Stack[string]'; $stack.Push($root.FullName)
    while ($stack.Count -gt 0) {
        $dir=$stack.Pop()
        foreach ($i in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($i.PSIsContainer) { $stack.Push($i.FullName); continue }
            if ($i.LastWriteTime -lt $cut) {
                try { $n=$i.Length; Remove-Item -LiteralPath $i.FullName -Force -ErrorAction Stop; $bytes += $n } catch { }
            }
        }
    }
    return $bytes
}
function Get-ProblemDevices {
    # 22 = disabled on purpose, 45 = not connected.
    @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -ErrorAction SilentlyContinue | Where-Object { $_.ConfigManagerErrorCode -notin @(22,45) })
}
function Install-SystemUpdates {
    if (-not $script:State.PSObject.Properties['DriverFailed']) { $script:State | Add-Member -NotePropertyName DriverFailed -NotePropertyValue @() }
    if (-not $script:State.PSObject.Properties['DriverTried']) { $script:State | Add-Member -NotePropertyName DriverTried -NotePropertyValue @() }
    # Fresh, unmanaged PCs only. Respect update policies rather than resetting them.
    $wu='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $policy=Get-ItemProperty -LiteralPath $wu -ErrorAction SilentlyContinue
    $au=Get-ItemProperty -LiteralPath "$wu\AU" -ErrorAction SilentlyContinue
    $mdm=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Update' -ErrorAction SilentlyContinue
    if ($policy.WUServer -or $au.UseWUServer -eq 1 -or $policy.DisableWindowsUpdateAccess -eq 1 -or $policy.DoNotConnectToWindowsUpdateInternetLocations -eq 1 -or $policy.SetDisableUXWUAccess -eq 1 -or $au.NoAutoUpdate -eq 1 -or $mdm.AllowAutoUpdate -eq 5 -or ($mdm.AllowUpdateService -eq 0 -and $null -ne $mdm.AllowUpdateService)) {
        Result 'Windows Update' 'AVISO' 'Hay una politica de bloqueo o administracion. No se modifica ni se elude; revisar la configuracion antes de continuar.'
        return
    }
    # Normal Windows services are trigger-start/manual. Only correct Disabled;
    # never force permanent automatic startup or reset Windows Update caches.
    foreach ($name in @('wuauserv','BITS')) {
        $path="HKLM:\SYSTEM\CurrentControlSet\Services\$name"
        $r=Get-ItemProperty -LiteralPath $path
        $svc=Get-Service -Name $name
        if ([int]$r.Start -eq 4) {
            if ($policy -or $au -or $mdm) {
                Result 'Windows Update' 'AVISO' "$name deshabilitado y existen politicas; no se cambian servicios administrados."
                return
            }
            Add-Journal ([pscustomobject]@{Type='Service';Name=$name;Start=[int]$r.Start;DelayedExists=($r.PSObject.Properties.Name -contains 'DelayedAutoStart');Delayed=$r.DelayedAutoStart;Running=($svc.Status -eq 'Running')})
            Set-Service -Name $name -StartupType Manual
            Result $name 'OK' 'Rehabilitado en inicio manual; respaldo disponible.'
        }
    }
    Start-Service -Name wuauserv
    $systemInfo=New-Object -ComObject Microsoft.Update.SystemInfo
    $session=New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID='TECNOFIX PostInstall'
    $searcher=$session.CreateUpdateSearcher()
    $searcher.Online=$true
    # Default configured update service; no forced Microsoft Update/WSUS bypass.
    $allowed=@('0fa1201d-4330-4fa8-8ae9-b877473b6441','e6cf1350-c01b-414d-a61f-263d14d133b4','e0789628-ce08-4437-be74-2495b842f43b','28bc880e-0592-4cbf-8f95-c79b17911d5f','cd5ffd1e-e932-4e3a-bf74-18bf0b1bbd83')
    $attempted=@{}
    $drivers=-not $SkipDrivers -and $policy.ExcludeWUDriversInQualityUpdate -ne 1 -and $mdm.ExcludeWUDriversInQualityUpdate -ne 1
    for ($round=1; $round -le 4; $round++) {
        if ($systemInfo.RebootRequired) {
            $script:NeedReboot=$true; $script:RepeatStage=$true
            Result 'Windows Update' 'AVISO' 'Reinicio pendiente; se reanudara esta etapa.'
            return
        }
        Write-Host "Windows Update: buscando actualizaciones (ronda $round/4)..."
        $found=$searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software' and BrowseOnly=0")
        if ([int]$found.ResultCode -ne 2) {
            Result 'Windows Update' 'ERROR' "Busqueda incompleta (codigo $($found.ResultCode)); revisar Windows Update manualmente."
            return
        }
        $queue=New-Object -ComObject Microsoft.Update.UpdateColl
        $driverList=@()
        if ($drivers) {
            try {
                $driverFound=$searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver' and BrowseOnly=0")
                if ([int]$driverFound.ResultCode -ne 2) { throw "codigo $($driverFound.ResultCode)" }
                for ($i=0; $i -lt $driverFound.Updates.Count; $i++) {
                    $u=$driverFound.Updates.Item($i)
                    # Firmware/BIOS is never flashed unattended.
                    if (-not $u.DriverClass -or $u.DriverClass -eq 'Firmware') { Result 'WU controlador' 'AVISO' "Instalar a mano con el cargador conectado: $($u.Title)"; continue }
                    # CanRequestUserInput only says "may ask"; most drivers carry it. ForceQuiet stays on.
                    if (-not $attempted.ContainsKey($u.Identity.UpdateID) -and $u.Identity.UpdateID -notin $script:State.DriverTried) { $driverList+=$u }
                }
                # Optional drivers only for devices that still report a problem.
                $broken=@(Get-ProblemDevices | ForEach-Object { $_.HardwareID; $_.CompatibleID } | Where-Object { $_ })
                if ($broken.Count) {
                    $optional=$searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver' and BrowseOnly=1")
                    for ($i=0; $i -lt $optional.Updates.Count; $i++) {
                        $u=$optional.Updates.Item($i)
                        if ($u.DriverClass -and $u.DriverClass -ne 'Firmware' -and $broken -contains $u.DriverHardwareID -and -not $attempted.ContainsKey($u.Identity.UpdateID) -and $u.Identity.UpdateID -notin $script:State.DriverTried) { $driverList+=$u }
                    }
                }
            } catch { Result 'WU controladores' 'ERROR' "Busqueda de controladores: $($_.Exception.Message)" }
        }
        for ($i=0; $i -lt $found.Updates.Count; $i++) {
            $u=$found.Updates.Item($i)
            $cats=@(for ($j=0; $j -lt $u.Categories.Count; $j++) { $u.Categories.Item($j).CategoryID })
            $known=@($cats | Where-Object { $_ -in $allowed }).Count -gt 0
            if (-not $known -or $cats -contains '3689bdc8-b205-4af4-8d4a-a63924c5e9d5' -or $u.Title -match '(?i)preview|preliminar|aper[cç]u|insider|feature update|actualizaci.n de caracter.sticas|enablement package|paquete de habilitaci.n|^Windows (10|11),?\s+(version|versi.n)\s') {
                Result 'WU filtro' 'OMITIDO' $u.Title; continue
            }
            if ($u.InstallationBehavior.CanRequestUserInput) { Result 'WU filtro' 'AVISO' "Requiere intervencion: $($u.Title)"; continue }
            if ($attempted.ContainsKey($u.Identity.UpdateID)) { continue }
            [void]$queue.Add($u)
        }
        # Network drivers go last: installing one can drop the connection mid-download.
        foreach ($u in @($driverList | Where-Object { $_.DriverClass -ne 'Networking' }) + @($driverList | Where-Object { $_.DriverClass -eq 'Networking' })) { [void]$queue.Add($u) }
        if ($queue.Count -eq 0) {
            $failedDrivers=@($script:State.DriverFailed | Where-Object { $_ } | Select-Object -Unique)
            if ($failedDrivers.Count) { Result 'WU controladores' 'AVISO' "No se instalaron (revisar a mano): $($failedDrivers -join '; ')" }
            if ($round -eq 1) { Result 'Windows Update' 'OK' 'No se encontraron actualizaciones elegibles para esta etapa.' }
            else { Result 'Windows Update' 'OK' 'No se encontraron nuevas actualizaciones elegibles sin intentar.' }
            return
        }
        $hadFailure=$false
        for ($i=0; $i -lt $queue.Count; $i++) {
            $u=$queue.Item($i)
            $attempted[$u.Identity.UpdateID]=$true
            try {
                $installer=$session.CreateUpdateInstaller()
                if ($installer.IsBusy -or $installer.RebootRequiredBeforeInstallation -or $systemInfo.RebootRequired) {
                    if ($installer.RebootRequiredBeforeInstallation -or $systemInfo.RebootRequired) { $script:NeedReboot=$true; $script:RepeatStage=$true }
                    else { $script:PauseStage=$true; $script:RepeatStage=$true }
                    Result 'Windows Update' 'AVISO' 'Otra instalacion activa o reinicio pendiente; comprobar informe.'
                    return
                }
                Write-Host "WU [$($i+1)/$($queue.Count)]: $($u.Title)"
                Show-Status "$($script:StageLabel) - actualizacion $($i+1) de $($queue.Count)"
                if (-not $u.EulaAccepted) { $u.AcceptEula() }
                $single=New-Object -ComObject Microsoft.Update.UpdateColl
                [void]$single.Add($u)
                if (-not $u.IsDownloaded) {
                    $downloader=$session.CreateUpdateDownloader()
                    $downloader.Updates=$single
                    $download=$downloader.Download()
                    $dr=$download.GetUpdateResult(0)
                    if ([int]$dr.ResultCode -ne 2 -or -not $u.IsDownloaded) { throw ('Descarga fallida: resultado {0}, HRESULT 0x{1:X8}' -f $dr.ResultCode,([int]$dr.HResult)) }
                }
                $installer.Updates=$single
                $installer.AllowSourcePrompts=$false
                $installer.ForceQuiet=$true
                $installed=$installer.Install()
                $ir=$installed.GetUpdateResult(0)
                # One try per intervention, so a driver offered again cannot keep rebooting the PC.
                if ($u.Type -eq 2) { $script:State.DriverTried=@($script:State.DriverTried)+@($u.Identity.UpdateID); Save-State }
                if ([int]$ir.ResultCode -eq 2) { Result 'WU instalacion' 'OK' $u.Title }
                elseif ($u.Type -eq 2) {
                    Result 'WU controlador' 'AVISO' ('No se instalo {0}: resultado {1}, HRESULT 0x{2:X8}' -f $u.Title,$ir.ResultCode,([int]$ir.HResult))
                    $script:State.DriverFailed=@($script:State.DriverFailed)+@($u.Title); Save-State
                }
                else {
                    $hadFailure=$true
                    Result 'WU instalacion' 'ERROR' ('{0}: resultado {1}, HRESULT 0x{2:X8}' -f $u.Title,$ir.ResultCode,([int]$ir.HResult))
                }
                if ($installed.RebootRequired -or $systemInfo.RebootRequired) {
                    $script:NeedReboot=$true; $script:RepeatStage=$true
                    Result 'Windows Update' 'AVISO' 'Reinicio requerido; se reanudara esta etapa.'
                    return
                }
            } catch {
                if ($u.Type -eq 2) { Result 'WU controlador' 'AVISO' ('No se instalo '+$u.Title+': '+$_.Exception.Message); continue }
                $hadFailure=$true
                Result 'WU instalacion' 'ERROR' ($u.Title+': '+$_.Exception.Message)
            }
        }
        if ($hadFailure) { Result 'Windows Update' 'AVISO' 'Hubo errores. Revisar el informe y repetir -UpdatesOnly tras resolverlos.'; return }
    }
    $script:RepeatStage=$true
    Result 'Windows Update' 'AVISO' 'Limite de cuatro rondas alcanzado; se comprobara otra vez.'
}

# -------- Main --------
$os=Get-CimInstance Win32_OperatingSystem
$cs=Get-CimInstance Win32_ComputerSystem
$build=[int]$os.BuildNumber
if ($os.ProductType -ne 1 -or $build -lt 19045 -or -not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') { throw 'Se requiere Windows 10 22H2 o Windows 11, x64 (Intel/AMD), no Server ni ARM.' }
if ($cs.PartOfDomain -and -not $Restore -and -not $Preview -and -not $CancelResume) { throw 'Equipo unido a dominio: no aplicar este perfil domestico.' }
$script:SameUser=($cs.UserName -and $cs.UserName -ieq $identity.Name -and (-not $LaunchSid -or $LaunchSid -eq $sid))
# Installed RAM: integrated graphics can hide part of it (4 GB would read as 3).
$installedRam=(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object -Property Capacity -Sum).Sum
if (-not $installedRam) { $installedRam=$cs.TotalPhysicalMemory }
$ram=[int][math]::Round($installedRam/1GB)
Write-Host "TECNOFIX 1.8 | $($os.Caption) | build $build | RAM $ram GiB | $($cs.Model)"
Write-Host "Office: $Office ($OfficeBits bits) | Apps: $(-not $SkipApps) | Optimizar: $(-not $SkipOptimization) | Limpieza: $(-not $SkipCleanup) | Windows Update: $(-not $SkipUpdates)"
if ($build -lt 22000) { Write-Warning 'Windows 10: comprobar ESU y advertir que la combinacion Windows 10 22H2 + Office LTSC 2024 ya no tiene soporte completo de Microsoft. El script no activa ESU.' }
if (-not $script:SameUser) { Write-Warning 'Ejecutar desde la sesion del usuario final con elevacion de la misma cuenta. Se omitiran los cambios HKCU y OneDrive.' }
if ($KeepOneDrive -and $RemoveOneDrive) { throw 'KeepOneDrive y RemoveOneDrive son incompatibles.' }
# Tweak selection: an exact list, or everything up to the level. Keep* switches still apply.
$keep=@{'navegadores'=[bool]$KeepBrowserBackground;'xbox'=[bool]$KeepXbox;'onedrive'=[bool]$KeepOneDrive;'animaciones'=[bool]$KeepAnimations;'inicio'=[bool]$KeepStartup;'temporales'=[bool]$SkipCleanup}
$selected=@(Select-Tweaks | Where-Object { -not $keep[$_] })
if ($RemoveOneDrive -and $selected -notcontains 'onedrive') { $selected+='onedrive' }
if ($selected -notcontains 'navegadores') { $KeepBrowserBackground=$true }
if ($selected -notcontains 'xbox') { $KeepXbox=$true }
if ($selected -notcontains 'onedrive') { $KeepOneDrive=$true }
if ($selected -notcontains 'animaciones') { $KeepAnimations=$true }
if ($selected -notcontains 'inicio') { $KeepStartup=$true }
if ($selected -notcontains 'temporales') { $SkipCleanup=$true }
$Tweaks=$selected -join ','
if ($Preview) {
    if ($Resume -or $ScheduledResume -or $CancelResume -or $AutoRestart) { throw 'Preview no se combina con reanudacion o reinicio automatico.' }
    if ($Restore) { throw 'Preview y Restore no se combinan.' }
    Write-Host 'MODO SIMULACION: sin instalaciones, descargas, cambios ni limpieza.'
    if (-not $SkipApps) { Write-Host "Apps: $((Select-Apps $AppList) -join ', ')." }
    if (-not $SkipOptimization) { Write-Host "Edge/Chrome segundo plano: $(-not $KeepBrowserBackground); Xbox: $(-not $KeepXbox); OneDrive (si es seguro): $(-not $KeepOneDrive); desinstalar OneDrive: $(-not $KeepOneDrive); animaciones: $(-not $KeepAnimations); inicio conocido: $(-not $KeepStartup); inventario de inicio." }
    if (-not $SkipOptimization) { Write-Host "Optimizaciones: $($selected -join ', ')." }
    if ($RemoveBloat) { Write-Host 'Programas preinstalados: se quitan sin preguntar antivirus de prueba, promociones, extras del fabricante y Microsoft 365 de fabrica sin cuenta iniciada.' }
    if ($RemoveBloat -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'tecnofix-bloatware.ps1'))) { & (Join-Path $PSScriptRoot 'tecnofix-bloatware.ps1') -Auto -ListOnly }
    if (-not $SkipCleanup) { Write-Host 'Limpieza: archivos temporales del usuario de mas de 48 horas.' }
    if (-not $SkipUpdates) { Write-Host "Windows Update: actualizaciones estables elegibles; controladores: $(-not $SkipDrivers) (sin firmware/BIOS); sin upgrades ni reinicio forzado." }
    if (-not $SkipOptimization) { Write-Host 'Proteccion del sistema: se activa y se crea un punto de restauracion.' }
    if ($Office -in @('ProPlus','Standard')) { Write-Host "Idioma de Office: $OfficeLanguage -> $(Get-OfficeLanguageXml); quitar Office de fabrica: $RemoveTrialOffice (pide confirmacion)." }
    Write-Host "Internet ahora: $(Test-Internet)"
    Snapshot | Format-List | Out-Host
    exit 0
}
$root=Join-Path $env:ProgramData 'TECNOFIX-PostInstall'
if (-not (Test-Path -LiteralPath $root)) { New-Item -ItemType Directory -Path $root | Out-Null }
if ((Get-Item -LiteralPath $root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Carpeta de trabajo inesperada (reparse point).' }
# Restrict backups/logs to administrators and SYSTEM; never load rollback data from a foreign machine.
$acl=Get-Acl -LiteralPath $root
$acl.SetAccessRuleProtection($true,$false)
$acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
foreach ($r in @($acl.Access)) { [void]$acl.RemoveAccessRuleAll($r) }
foreach ($s in @('S-1-5-18','S-1-5-32-544')) {
    $account=New-Object Security.Principal.SecurityIdentifier($s)
    $rule=New-Object Security.AccessControl.FileSystemAccessRule($account,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
    $acl.AddAccessRule($rule)
}
Set-Acl -LiteralPath $root -AclObject $acl

# -------- durable coordinator (one active run per PC) --------
$script:ActivePath=Join-Path $root 'Activo.clixml'
$script:TaskName='TECNOFIX-PostInstall-Resume'
$script:State=$null
$script:KeepActive=$false
$script:RestartNow=$false
$script:NoDefaults=$false
$lockPath=Join-Path $root 'Ejecucion.lock'
foreach ($path in @($script:ActivePath,$lockPath,($script:ActivePath+'.tmp'),($script:ActivePath+'.bak'))) {
    if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Archivo de control inesperado.' }
}
try { $lock=[IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None') }
catch { throw 'Otra ejecucion TECNOFIX esta activa. Esperar a que termine.' }
function Save-State {
    $script:State.Results=@($script:Results.ToArray())
    $tmp=$script:ActivePath+'.tmp'
    $script:State | Export-Clixml -LiteralPath $tmp -Depth 12
    if ([IO.File]::Exists($script:ActivePath)) { [IO.File]::Replace($tmp,$script:ActivePath,($script:ActivePath+'.bak')) }
    else { [IO.File]::Move($tmp,$script:ActivePath) }
}
function Remove-ResumeTask {
    # Only "not found" means there is no task; any other query error is raised.
    try { $null=Get-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -ErrorAction Stop }
    catch { if ($_.CategoryInfo.Category -eq 'ObjectNotFound') { return }; throw }
    Unregister-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -Confirm:$false -ErrorAction Stop
}
function Register-ResumeTask {
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $runner=Join-Path $script:RunDir 'Motor-reanudacion.ps1'
    $act=New-ScheduledTaskAction -Execute $exe -Argument ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File '+(Quote-Arg $runner)+' -Resume -ScheduledResume -PauseAtEnd') -WorkingDirectory $script:RunDir
    $tr=New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
    $tr.Delay='PT45S'
    # Safety net: whatever happens, the task stops firing after seven days.
    $script:ResumeUntil=(Get-Date).AddDays(7)
    $tr.EndBoundary=$script:ResumeUntil.ToString('s')
    $pr=New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
    $st=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -Action $act -Trigger $tr -Principal $pr -Settings $st -Description 'TECNOFIX: reanudar intervencion pendiente en la misma cuenta. Se elimina al terminar o cancelar.' -Force | Out-Null
}
function Test-SameBoot([string]$Saved,[string]$Current) {
    if ($Saved -eq $Current) { return $true }
    # LastBootUpTime moves when the clock is corrected, common right after installing Windows.
    try { return [math]::Abs((([datetime]$Saved)-([datetime]$Current)).TotalSeconds) -lt 60 } catch { return $false }
}
function Test-RebootPending {
    if ($script:NeedReboot) { return $true }
    foreach ($key in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')) {
        if (Test-Path -LiteralPath $key) { return $true }
    }
    try { $info=New-Object -ComObject Microsoft.Update.SystemInfo; return [bool]$info.RebootRequired } catch { return $false }
}
function Suspend-ForReboot {
    # Count requests, not logons; never loop on a stale reboot flag in the same boot.
    $script:State.Reboots=[int]$script:State.Reboots+1
    $script:State.WaitBoot=$boot
    if ($script:State.Reboots -gt 8) {
        $script:State.AutoRestart=$false
        $script:State.Blocked=$true
        Result 'Reanudacion' 'ERROR' 'Limite de ocho reinicios alcanzado. Revisar Windows Update y cancelar o retomar manualmente.'
        Remove-ResumeTask
    } else {
        Result 'Reanudacion' 'AVISO' ('Reinicio '+$script:State.Reboots+'/8. Usar Reiniciar (no Apagar). Continuara al iniciar sesion con la misma cuenta.')
        $script:RestartNow=[bool]$script:State.AutoRestart
    }
    Save-State
    $script:KeepActive=$true
}
function Run-Stage([string]$Name,[scriptblock]$Action,[switch]$Network) {
    if ($script:KeepActive -or $script:State.Done -contains $Name) { return }
    # Checkpoint before executing anything with side effects.
    if (Test-RebootPending) { Suspend-ForReboot; return }
    if ($Network -and -not (Wait-Internet)) {
        $script:CurrentStage=$Name
        Result $Name 'AVISO' 'Sin Internet: etapa pendiente.'
        $script:CurrentStage=''; $script:Pending+=$Name; Save-State; return
    }
    while ($true) {
        # Counters are persisted before running, so an interrupted stage cannot loop forever.
        $script:State.Total[$Name]=[int]$script:State.Total[$Name]+1
        if ($script:State.Total[$Name] -gt 10) {
            Result $Name 'ERROR' 'Demasiados intentos de esta etapa; no se reintenta mas. Revisar manualmente.'
            $script:State.Done=@($script:State.Done)+@($Name); Save-State; return
        }
        $script:State.Tries[$Name]=[int]$script:State.Tries[$Name]+1
        # Results of an earlier attempt are superseded by this one.
        foreach ($r in $script:Results) { if ($r.Etapa -eq $Name -and ($r.Estado -eq 'ERROR' -or $r.Detalle -eq 'Sin Internet: etapa pendiente.')) { $r.Estado='REINTENTADO' } }
        Save-State
        $number=[array]::IndexOf($script:StageNames,$Name)+1
        Write-Host ("`n=== Etapa {0} de {1}: {2} === inicio {3:HH:mm}" -f $number,$script:StageNames.Count,$Name,(Get-Date)) -ForegroundColor Cyan
        $script:Percent=[int](100*($number-1)/$script:StageNames.Count)
        $script:StageLabel="Etapa $number de $($script:StageNames.Count): $Name"
        Show-Status $script:StageLabel
        $script:RepeatStage=$false; $script:NeedReboot=$false; $script:PauseStage=$false
        $script:CurrentStage=$Name
        Step $Name $Action
        $script:CurrentStage=''
        $failed=@($script:Results | Where-Object { $_.Etapa -eq $Name -and $_.Estado -eq 'ERROR' }).Count
        if (-not $script:RepeatStage -and -not $failed) { $script:State.Done=@($script:State.Done)+@($Name) }
        Save-State
        if (Test-RebootPending) { Suspend-ForReboot; return }
        if ($script:PauseStage) {
            $script:KeepActive=$true
            Result $Name 'AVISO' 'Otra instalacion en curso. Esperar y usar Cierre y pendientes > Reanudar, o iniciar sesion nuevamente.'
            Save-State; return
        }
        # A second Windows Update batch without reboot continues in the same run.
        if ($script:RepeatStage) { continue }
        if (-not $failed) { return }
        if ($script:State.Tries[$Name] -ge 3) {
            # Only network stages are worth another logon; local ones close with their error.
            if ($Network) { $script:Pending+=$Name } else { $script:State.Done=@($script:State.Done)+@($Name); Save-State }
            return
        }
        Write-Host "Reintentando $Name en 20 segundos..." -ForegroundColor Yellow
        Start-Sleep -Seconds 20
    }
}
function Ensure-WinGet {
    if (-not $script:Winget) { $script:Winget=Find-TecnofixWinGet }
}
$boot=$os.LastBootUpTime.ToUniversalTime().ToString('o')
try {
    if ($ScheduledResume -and -not $Resume) { throw 'ScheduledResume requiere Resume.' }
    if ($Resume -and $CancelResume) { throw 'Elegir reanudar o cancelar, no ambos.' }
    if ($Resume -or $CancelResume) {
        if (-not (Test-Path -LiteralPath $script:ActivePath)) { Remove-ResumeTask; Write-Host 'No hay intervencion pendiente.'; exit 0 }
        try { $script:State=Import-Clixml -LiteralPath $script:ActivePath }
        catch {
            $backup=$script:ActivePath+'.bak'; $script:State=$null
            if (Test-Path -LiteralPath $backup) { try { $script:State=Import-Clixml -LiteralPath $backup } catch {} }
        }
        if (-not $script:State) {
            # An unreadable state must not leave a logon task that can never be cancelled.
            if (-not $CancelResume) { Remove-ResumeTask; throw 'Estado de reanudacion ilegible. Usar Cierre y pendientes > Cancelar.' }
            Remove-ResumeTask; Remove-Item -LiteralPath $script:ActivePath -Force
            Write-Host 'Estado ilegible eliminado y reanudacion cancelada. Los informes se conservan.'
            exit 0
        }
        if ($script:State.Computer -ne $env:COMPUTERNAME -or $script:State.SID -ne $sid -or -not $script:SameUser) { throw 'Reanudar o cancelar desde la misma cuenta administradora que inicio la intervencion.' }
        if ($CancelResume) {
            Remove-ResumeTask
            Remove-Item -LiteralPath $script:ActivePath -Force
            Remove-Item -LiteralPath ($script:ActivePath+'.bak') -Force -ErrorAction SilentlyContinue
            Write-Host 'Reanudacion cancelada. Los cambios ya realizados y los informes se conservan.'
            exit 0
        }
        if ($script:State.Finished) {
            Remove-ResumeTask; Remove-Item -LiteralPath $script:ActivePath -Force
            $done=Join-Path (Join-Path $root $script:State.RunId) 'Resultados.csv'
            if (Test-Path -LiteralPath (Split-Path $done -Parent)) { $script:State.Results | Export-Csv -LiteralPath $done -NoTypeInformation -Encoding UTF8 }
            Write-Host "La intervencion ya habia terminado. Tarea eliminada. Informe: $done"
            if (@($script:State.Results | Where-Object Estado -eq 'ERROR').Count) { exit 1 }
            exit 0
        }
        if ($script:State.Version -ne '1.5' -or $script:State.RunId -notmatch '^\d{8}-\d{6}-[a-f0-9]{6}$') { throw 'Estado de reanudacion incompatible.' }
        $script:RunDir=Join-Path $root $script:State.RunId
        if ((Get-Item -LiteralPath $script:RunDir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Carpeta de sesion inesperada.' }
        # A manual resume may come from a newer script: the logon task must run that one.
        $runner=Join-Path $script:RunDir 'Motor-reanudacion.ps1'
        if (-not $ScheduledResume -and $PSCommandPath -ne $runner) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $runner -Force
            Write-Host 'La reanudacion usa a partir de ahora esta version de TECNOFIX.'
            foreach ($name in $script:Helpers) {
                $helper=Join-Path $PSScriptRoot $name
                if (Test-Path -LiteralPath $helper) { Copy-Item -LiteralPath $helper -Destination $script:RunDir -Force }
            }
        }
        foreach ($k in $script:State.Options.Keys) { Set-Variable -Name $k -Value $script:State.Options[$k] -Scope Script }
        if (-not $script:State.Options.ContainsKey('Tweaks')) { $Tweaks=''; $script:NoDefaults=$true }
        foreach ($r in $script:State.Results) { $script:Results.Add($r) }
        if (($AutoRestart -or $NoAutoRestart) -and -not $ScheduledResume) { $script:State.AutoRestart=-not $NoAutoRestart; Save-State }
        if (Test-SameBoot $script:State.WaitBoot $boot) { Write-Host 'Todavia falta reiniciar Windows (usar Reiniciar, no Apagar). No se repiten instalaciones.'; exit 4 }
        if ($script:State.Blocked) {
            if ($ScheduledResume) {
                try { Remove-ResumeTask } catch { Write-Warning $_.Exception.Message }
                Write-Host 'Intervencion bloqueada: usar menu manualmente.'; exit 4
            }
            # The task is removed when blocked. Explicit manual resume allows a new batch.
            $script:State.Blocked=$false; $script:State.Total=@{}; $script:State.Tries=@{}; $script:State.Reboots=0; $script:State.AutoRestart=([bool]$AutoRestart -and -not $NoAutoRestart)
        }
        $script:State.WaitBoot=''; Save-State
        if (-not $ScheduledResume -or -not (Get-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -ErrorAction SilentlyContinue)) { Register-ResumeTask }
    } elseif (Test-Path -LiteralPath $script:ActivePath) {
        throw 'Hay una intervencion pendiente. Reanudarla o cancelarla (menu Cierre y pendientes) antes de iniciar otra.'
    } else {
        $script:RunDir=Join-Path $root ((Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+([guid]::NewGuid().ToString('N').Substring(0,6)))
        New-Item -ItemType Directory -Path $script:RunDir | Out-Null
        if (-not $Restore) {
            if (-not $script:SameUser) { throw 'Para reanudar con seguridad, iniciar en la cuenta administradora final, no elevar con otra cuenta.' }
            if ($RemoveTrialOffice -and $Office -in @('ProPlus','Standard')) {
                # Ask before arming persistence; only consumer products are ever offered.
                $c2r=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
                $ids=@([string]$c2r.ProductReleaseIds -split ',' | Where-Object {$_})
                $other=@($ids | Where-Object {$_ -notin @('O365HomePremRetail','OneNoteFreeRetail')})
                $answer=''
                if ($ids -contains 'O365HomePremRetail' -and -not $other.Count) {
                    Write-Host "Office detectado: $($ids -join ', '). Si el cliente paga Microsoft 365, NO quitarlo." -ForegroundColor Yellow
                    $answer=Read-Host 'Escribir QUITAR para desinstalarlo, o Enter para conservarlo'
                }
                if ($answer -ceq 'QUITAR') { $TrialIds=$ids -join ',' } else { $RemoveTrialOffice=$false }
            } else { $RemoveTrialOffice=$false }
            $options=@{}
            foreach ($k in @('Office','OfficeBits','KeepOneDrive','KeepXbox','KeepAnimations','KeepStartup','KeepBrowserBackground','RemoveOneDrive','SkipApps','SkipOptimization','SkipCleanup','SkipUpdates','UpdatesOnly','OdtPath','SkipDrivers','RemoveTrialOffice','OfficeLanguage','TrialIds','RemoveBloat','SkipDefaults','StartLayout','AppList','Tweaks','Level')) { $options[$k]=Get-Variable -Name $k -ValueOnly; if ($options[$k] -is [System.Management.Automation.SwitchParameter]) { $options[$k]=[bool]$options[$k] } }
            if ($OdtPath) {
                # A local installer on a USB may disappear after reboot.
                $source=(Resolve-Path -LiteralPath $OdtPath).Path; Assert-MicrosoftSigned $source
                $OdtPath=Join-Path $script:RunDir 'ODT-local.exe'; Copy-Item -LiteralPath $source -Destination $OdtPath
                $options['OdtPath']=$OdtPath
            }
            Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $script:RunDir 'Motor-reanudacion.ps1')
            foreach ($name in $script:Helpers) {
                $helper=Join-Path $PSScriptRoot $name
                if (Test-Path -LiteralPath $helper) { Copy-Item -LiteralPath $helper -Destination $script:RunDir }
            }
            $script:State=[pscustomobject]@{Version='1.5';Computer=$env:COMPUTERNAME;SID=$sid;RunId=(Split-Path $script:RunDir -Leaf);Options=$options;AutoRestart=[bool]$AutoRestart;Done=@();Tries=@{};Total=@{};Round=0;Finished=$false;OfficeStarted=$false;TrialRemoved=$false;Reboots=0;WaitBoot='';Blocked=$false;Results=@()}
            Save-State
            # Do not start installations until persistence is successfully armed.
            Register-ResumeTask
        }
    }
    $script:JournalPath=Join-Path $script:RunDir 'Cambios.clixml'
    $script:DetailLog=Join-Path $script:RunDir 'Detalle.log'
    if (Test-Path -LiteralPath $script:JournalPath) { foreach ($entry in (Import-Clixml -LiteralPath $script:JournalPath).Entries) { $script:Journal.Add($entry) } }
    # Keep the PC awake while this process runs; released automatically on exit.
    try {
        Add-Type -Namespace Tecnofix -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
        $null=[Tecnofix.Power]::SetThreadExecutionState([uint32]2147483651)
    } catch { Write-Warning 'No se pudo bloquear la suspension; evitar que el equipo se duerma.' }
    try {
        Add-Type -Namespace Tecnofix -Name Term -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int id); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint mode); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint mode);'
        $mode=[uint32]0; $script:ConsoleIn=[Tecnofix.Term]::GetStdHandle(-10)
        if ([Tecnofix.Term]::GetConsoleMode($script:ConsoleIn,[ref]$mode)) {
            # Clear QuickEdit (0x40); 0x80 makes the change effective.
            if ([Tecnofix.Term]::SetConsoleMode($script:ConsoleIn,[uint32](([int64]$mode -band -65) -bor 128))) { $script:ConsoleMode=$mode }
        }
    } catch { Write-Warning 'No se pudo desactivar la seleccion con clic; no hacer clic dentro de la ventana.' }
    Start-Transcript -LiteralPath (Join-Path $script:RunDir 'Ejecucion.log') -Append | Out-Null; $script:TranscriptStarted=$true
    if ($Restore) {
        if ($RestoreFrom) {
            $full=(Resolve-Path -LiteralPath $RestoreFrom).Path
            if (-not $full.StartsWith(($root+'\'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Restaurar un respaldo local de la carpeta protegida TECNOFIX-PostInstall.' }
            Write-Host "Respaldo usado: $full"
            $before=@($script:Results | Where-Object Estado -eq 'ERROR').Count
            Restore-Changes $full
            if ((Split-Path $full -Leaf) -eq 'Cambios.clixml' -and @($script:Results | Where-Object Estado -eq 'ERROR').Count -eq $before) {
                Move-Item -LiteralPath $full -Destination (Join-Path (Split-Path $full -Parent) 'Cambios.restaurado.clixml') -Force
            }
        } else {
            $journals=@(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'Cambios.clixml' } | Where-Object {
                if (-not (Test-Path -LiteralPath $_)) { return $false }
                $j=Import-Clixml -LiteralPath $_
                $j.Computer -eq $env:COMPUTERNAME -and $j.SID -eq $sid -and @($j.Entries).Count -gt 0 })
            if (-not $journals.Count) { throw 'No se encontro un respaldo con cambios.' }
            # Newest first, so the oldest original value is the one that remains.
            foreach ($journal in $journals) {
                $before=@($script:Results | Where-Object Estado -eq 'ERROR').Count
                Write-Host "Respaldo: $journal"
                Restore-Changes $journal
                if (@($script:Results | Where-Object Estado -eq 'ERROR').Count -gt $before) { throw 'Restauracion detenida por errores; los respaldos restantes no se aplicaron.' }
                Move-Item -LiteralPath $journal -Destination (Join-Path (Split-Path $journal -Parent) 'Cambios.restaurado.clixml') -Force
            }
        }
        Write-Host 'Restauracion de configuracion finalizada. Reiniciar. No desinstala aplicaciones ni recupera temporales.'

    } else {
        $script:Stage=Join-Path $script:RunDir 'Descargas'; New-Item -ItemType Directory -Path $script:Stage -Force | Out-Null
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        # Same order and conditions as the calls below; used only for the on-screen counter.
        $script:StageNames=@(
            'Preparacion'
            if ($RemoveBloat) { 'Programas preinstalados' }
            if (-not $SkipApps -or $Office -ne 'None') { 'Dependencias' }
            if (-not $SkipApps) { Select-Apps $AppList }
            if ($Office -ne 'None') { 'Office' }
            if (-not $SkipApps -and -not $script:NoDefaults -and -not $SkipDefaults) { 'Predeterminados' }
            if (-not $SkipUpdates) { 'Windows Update' }
            if (-not $SkipOptimization -and -not $KeepOneDrive) { 'OneDrive' }
            if (-not $SkipOptimization) { 'Optimizacion' }
            if (-not $SkipCleanup) { 'Limpieza' }
            if ($StartLayout) { 'Menu Inicio' }
            if (-not $SkipApps -or $Office -eq 'LibreOffice') { 'Inventario de aplicaciones' }
            'Validacion final'
        )
        Run-Stage 'Preparacion' {
            Snapshot | Export-Clixml -LiteralPath (Join-Path $script:RunDir 'Antes.clixml')
            if (-not $SkipOptimization) {
                Save-Journal
            Step 'Punto de restauracion' {
                try {
                    Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
                    $before=(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Measure-Object SequenceNumber -Maximum).Maximum
                    # Windows allows one point per 24 h unless this value is lowered.
                    $key='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'; $name='SystemRestorePointCreationFrequency'
                    $old=(Get-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue).$name
                    try {
                        New-ItemProperty -LiteralPath $key -Name $name -Value 0 -PropertyType DWord -Force | Out-Null
                        Checkpoint-Computer -Description 'Antes de optimizar' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
                    } finally {
                        if ($null -eq $old) { Remove-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue }
                        else { New-ItemProperty -LiteralPath $key -Name $name -Value $old -PropertyType DWord -Force | Out-Null }
                    }
                    $after=(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Measure-Object SequenceNumber -Maximum).Maximum
                    if ($after -gt $before) { Result 'Punto de restauracion' 'OK' 'Creado y verificado.' }
                    else { Result 'Punto de restauracion' 'AVISO' 'No se pudo verificar; se conserva el respaldo individual.' }
                } catch { Result 'Punto de restauracion' 'AVISO' ('No disponible: '+$_.Exception.Message+'; se conserva el respaldo individual.') }
            }

            }
        }
        # Before installing: factory Office must be gone when Office LTSC is installed.
        if ($RemoveBloat) { Run-Stage 'Programas preinstalados' { Remove-Bloat } }
        if (-not $SkipApps -or $Office -ne 'None') {
            Run-Stage 'Dependencias' -Network -Action {
            Step 'WinGet' {
                $script:Winget=Find-TecnofixWinGet
                Result 'WinGet' 'OK' $script:Winget
                $code=Invoke-WinGet @('source','update','--name','winget')
                if ($code -ne 0) { Result 'Catalogo WinGet' 'AVISO' "No se pudo actualizar ($code); el catalogo puede estar desactualizado." }
            }

            }
        }
        if (-not $SkipApps) {
            foreach ($id in @(Select-Apps $AppList)) { Run-Stage $id -Network -Action { Ensure-WinGet; Install-App $id } }
        }
        if ($Office -ne 'None') { Run-Stage 'Office' -Network -Action { try { Ensure-WinGet } catch { if ($Office -eq 'LibreOffice') { throw }; Write-Warning 'WinGet no disponible para el respaldo ODT.' }; Install-Office $ram } }
        if (-not $SkipApps -and -not $script:NoDefaults -and -not $SkipDefaults) {
            # Repeated on every pass: an application may have been installed after the previous one.
            $script:State.Done=@($script:State.Done | Where-Object { $_ -and $_ -ne 'Predeterminados' })
            $script:State.Total['Predeterminados']=0
            foreach ($r in $script:Results) { if ($r.Etapa -eq 'Predeterminados') { $r.Estado='REINTENTADO' } }
            Run-Stage 'Predeterminados' { Install-Defaults }
        }
        if (-not $SkipUpdates) { Run-Stage 'Windows Update' -Network -Action { Install-SystemUpdates } }
        if (-not $SkipOptimization -and -not $KeepOneDrive) { Run-Stage 'OneDrive' { Remove-OneDrive } }
        if (-not $SkipOptimization) { Run-Stage 'Optimizacion' { Optimize-System; Invoke-Tweaks $build } }
        if (-not $SkipCleanup) { Run-Stage 'Limpieza' {
            Step 'Temporales' {
                # Only the final user's local Temp, not Windows Update, browser profiles, Downloads or Prefetch.
                if (-not $script:SameUser) { Result 'Temporales' 'OMITIDO' 'Sesion distinta.'; return }
                $n=Clean-OldTemp (Join-Path $env:LOCALAPPDATA 'Temp')
                Result 'Temporales' 'OK' ("{0:N2} MiB eliminados (mas de 48 h; bloqueados omitidos)." -f ($n/1MB))
            }

        } }
        if ($StartLayout) { Run-Stage 'Menu Inicio' { Set-StartMenu } }
        # Reports are rebuilt on every pass so they include late installs.
        $script:State.Done=@($script:State.Done | Where-Object { $_ -and $_ -notin @('Inventario de aplicaciones','Validacion final') })
        if (-not $SkipApps -or $Office -eq 'LibreOffice') {
            Run-Stage 'Inventario de aplicaciones' {
                Ensure-WinGet
                & $script:Winget list --source winget --accept-source-agreements --disable-interactivity | Out-File -LiteralPath (Join-Path $script:RunDir 'Apps.txt') -Encoding utf8
                if ($LASTEXITCODE -ne 0) { Result 'Inventario WinGet' 'AVISO' "Codigo $LASTEXITCODE" }
            }
        }
        Run-Stage 'Validacion final' {
        Step 'Validacion de seguridad' {
            $d=Get-MpComputerStatus -ErrorAction Stop
            if (-not $d.AntivirusEnabled -or -not $d.RealTimeProtectionEnabled) { Result 'Defender' 'AVISO' 'Proteccion no activa. Verificar antivirus/seguridad de Windows.' }
            else { Result 'Defender' 'OK' 'Antivirus y proteccion en tiempo real activos.' }
            foreach ($r in $script:Results) { if ($r.Paso -eq 'Dispositivo sin controlador') { $r.Estado='REINTENTADO' } }
            foreach ($dev in Get-ProblemDevices) { Result 'Dispositivo sin controlador' 'AVISO' "$($dev.Name) (codigo $($dev.ConfigManagerErrorCode)); revisar en el Administrador de dispositivos." }
            foreach ($s in @('wuauserv','BITS','CryptSvc')) {
                $p=Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$s" -ErrorAction SilentlyContinue
                if ($p -and $p.Start -eq 4) { Result $s 'AVISO' 'Estaba deshabilitado: revisar Windows Update.' }
            }
        }
            Snapshot | Export-Clixml -LiteralPath (Join-Path $script:RunDir 'Despues.clixml')
            Write-Host 'Pendiente manual: licencias Windows/Office/ESU, predeterminadas, drivers y pruebas de usuario. Capturas RAM no son un benchmark.'
        }
        if (-not $script:KeepActive) {
            if ($script:Pending.Count -and [int]$script:State.Round -lt 2) {
                $script:State.Round=[int]$script:State.Round+1; $script:State.Tries=@{}; $script:KeepActive=$true
                Result 'Reanudacion' 'AVISO' ('Pendiente: '+($script:Pending -join ', ')+'. Se reintenta al iniciar sesion de nuevo o con Cierre y pendientes > Reanudar.')
                Save-State
            } else {
            if ($script:Pending.Count) { Result 'Reanudacion' 'ERROR' ('Sin completar tras tres rondas: '+($script:Pending -join ', ')+'.') }
            # Commit terminal result before removing the trigger. No reboot loop.
            else { Result 'Reanudacion' 'OK' 'No quedan etapas programadas. Revisar errores/avisos del informe.' }
            $script:State.Finished=$true
            Save-State
            $script:Results | Export-Csv -LiteralPath (Join-Path $script:RunDir 'Resultados.csv') -NoTypeInformation -Encoding UTF8
            Remove-ResumeTask
            Remove-Item -LiteralPath $script:ActivePath -Force
            Remove-Item -LiteralPath ($script:ActivePath+'.bak') -Force -ErrorAction SilentlyContinue
            Write-Host 'Intervencion terminada. Tarea temporal eliminada.'
            }
        }
    }
} catch {
    Result 'Ejecucion' 'ERROR' $_.Exception.Message
    # Preserve state after unexpected errors, but stop unattended retries.
    if ($script:State -and (Test-Path -LiteralPath $script:ActivePath)) {
        $script:KeepActive=$true; $script:RestartNow=$false
        if ($script:State.SID -eq $sid -and $script:State.Computer -eq $env:COMPUTERNAME -and $script:SameUser) {
            $script:State.Blocked=$true
            try { Save-State } catch { Write-Warning $_.Exception.Message }
            try { Remove-ResumeTask } catch { Write-Warning $_.Exception.Message }
        }
    } elseif ($ScheduledResume) {
        try { Remove-ResumeTask } catch { Write-Warning $_.Exception.Message }
    }
} finally {
    try {
        if ($script:TranscriptStarted) {
            & { $ProgressPreference='Continue'; Write-Progress -Activity 'TECNOFIX' -Completed }
            if (-not $script:KeepActive -and $script:Stage -and (Test-Path -LiteralPath $script:Stage)) {
                try { Remove-Item -LiteralPath $script:Stage -Recurse -Force } catch { Result 'Limpieza descargas' 'AVISO' $_.Exception.Message }
            }
            $script:Results | Export-Csv -LiteralPath (Join-Path $script:RunDir 'Resultados.csv') -NoTypeInformation -Encoding UTF8
            $script:Results | Format-Table Paso,Estado,Detalle -AutoSize -Wrap | Out-Host
            if ($script:KeepActive) { $script:ExitCode=4 }
            elseif (@($script:Results | Where-Object Estado -eq 'ERROR').Count) { $script:ExitCode=1 }
            elseif (@($script:Results | Where-Object Estado -eq 'AVISO').Count) { $script:ExitCode=3 }
            Write-Host "Informe: $script:RunDir | Salida $script:ExitCode"
            Write-Summary
            Stop-Transcript | Out-Null
        } elseif (@($script:Results | Where-Object Estado -eq 'ERROR').Count) { $script:ExitCode=1 }
    } finally {
        if ($null -ne $script:ConsoleMode) { $null=[Tecnofix.Term]::SetConsoleMode($script:ConsoleIn,$script:ConsoleMode) }
        $lock.Dispose()
    }
    if ($PauseAtEnd -and -not $script:RestartNow) { [void](Read-Host 'Enter para cerrar esta ventana') }
}
if ($script:RestartNow) {
    # Only after saving state and closing logs. No force flag. User can abort.
    Write-Host 'Reinicio automatico en 30 segundos. Ctrl+C cancela esta solicitud.' -ForegroundColor Yellow
    Start-Sleep -Seconds 30
    try { if ((Test-Path -LiteralPath $script:ActivePath) -and (Import-Clixml -LiteralPath $script:ActivePath).RunId -eq $script:State.RunId) { Restart-Computer -ErrorAction Stop } } catch { Write-Warning 'Reinicio no realizado; reiniciar manualmente.'; if ($PauseAtEnd) { [void](Read-Host 'Enter para cerrar esta ventana') } }
}
exit $script:ExitCode
