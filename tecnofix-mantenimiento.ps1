# TECNOFIX - malware check, diagnosis and repair of a PC in use.
[CmdletBinding()]
param([switch]$ListOnly,[switch]$PauseAtEnd,[string]$UserSid)
$ErrorActionPreference='Stop'
function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }
function Note([string]$Step,[string]$State,[string]$Detail) {
    $script:Report+="[$State] ${Step}: $Detail"
    Say "[$State] ${Step}: $Detail" $(if ($State -eq 'OK') {'Green'} elseif ($State -eq 'INFO') {'Gray'} else {'Yellow'})
}
function Confirm-Action([string]$Prompt) { return ((Read-Host "$Prompt [S/N, Enter=N]") -eq 'S') }
function Get-Desktop {
    try {
        $path=(Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$script:Sid\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" -ErrorAction Stop).Desktop
        if ($path -and (Test-Path -LiteralPath $path)) { return $path }
    } catch { }
    return [Environment]::GetFolderPath('DesktopDirectory')
}
function Get-DefenderMode { try { [string](Get-MpComputerStatus -ErrorAction Stop).AMRunningMode } catch { '' } }
function Get-AvProducts { try { @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop) } catch { @() } }

# -------- suspicious security programs --------
function Get-UninstallEntries {
    $roots=@(
        @{Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*';PerUser=$false},
        @{Path='HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*';PerUser=$false},
        @{Path="Registry::HKEY_USERS\$script:Sid\Software\Microsoft\Windows\CurrentVersion\Uninstall\*";PerUser=$true})
    foreach ($root in $roots) {
        foreach ($item in @(Get-ItemProperty -Path $root.Path -ErrorAction SilentlyContinue)) {
            if (-not $item.DisplayName -or $item.SystemComponent -eq 1) { continue }
            [pscustomobject]@{Name=[string]$item.DisplayName;Publisher=[string]$item.Publisher;Key=[string]$item.PSChildName;PSPath=[string]$item.PSPath
                Uninstall=[string]$item.UninstallString;Quiet=[string]$item.QuietUninstallString;Msi=($item.WindowsInstaller -eq 1)
                Icon=[string]$item.DisplayIcon;Folder=[string]$item.InstallLocation;PerUser=$root.PerUser}
        }
    }
}
function Get-ProgramFile($Entry) {
    $icon=($Entry.Icon -replace ',-?\d+$','').Trim().Trim('"')
    if ($icon -match '\.exe$' -and (Test-Path -LiteralPath $icon)) { return $icon }
    if ($Entry.Folder) {
        $folder=$Entry.Folder.Trim().Trim('"')
        if ($folder -and (Test-Path -LiteralPath $folder)) {
            $found=Get-ChildItem -LiteralPath $folder -Filter *.exe -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(unins|uninst|setup)' } | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    return ''
}
function Get-Signer([string]$File) {
    if (-not $File) { return $null }
    try { $s=Get-AuthenticodeSignature -LiteralPath $File } catch { return $null }
    if ($s.Status -ne 'Valid') { return '' }
    return [string]$s.SignerCertificate.Subject
}
$script:Trusted='Microsoft|ESET|Kaspersky|Malwarebytes|Avast|AVG Technologies|Gen Digital|Norton|McAfee|Musarubra|Trellix|Bitdefender|Sophos|Trend Micro|Panda|WatchGuard|Avira|F-Secure|WithSecure|Doctor Web|Emsisoft|G ?DATA|K7|Quick Heal|Comodo|Xcitium|Webroot|Open Text|Cisco|SentinelOne|Sentinel Labs|CrowdStrike|Fortinet|Check Point|Symantec|Broadcom|IBM|Trusteer|Diebold|GAS Tecnologia|Topaz'
$script:Rogue='Segurazo|SAntivirus|ByteFence|Reimage|Restoro|Web ?Companion|PC Accelerate|MacKeeper'
$script:Aggressive='TotalAV|PCProtect|PC Protect|ScanGuard|SpyHunter|360 Total Security|Baidu|IObit|Advanced SystemCare|Outbyte|Driver ?Support'
$script:SecurityName='anti[- ]?virus|anti[- ]?malware|anti[- ]?spyware|internet security|total security|total protection|pc (cleaner|protect|repair|optimizer|booster|speed)|registry (cleaner|repair)|system (cleaner|optimizer|mechanic)'
function Find-SuspiciousAv {
    $registered=@(Get-AvProducts | ForEach-Object { [string]$_.displayName } | Where-Object { $_ })
    foreach ($entry in @(Get-UninstallEntries)) {
        $reason=$null; $marked=$false
        if ($entry.Name -match $script:Rogue) { $reason='Conocido como enganoso o no deseado.'; $marked=$true }
        elseif ($entry.Name -match $script:Aggressive) { $reason='Publicidad o cobros agresivos: decidir.' }
        else {
            $isRegistered=$false
            foreach ($name in $registered) { if ($entry.Name.IndexOf($name,[StringComparison]::OrdinalIgnoreCase) -ge 0) { $isRegistered=$true } }
            if (-not $isRegistered -and $entry.Name -notmatch $script:SecurityName) { continue }
            $signer=Get-Signer (Get-ProgramFile $entry)
            if ($null -ne $signer -and $signer -and $signer -match "\b($script:Trusted)\b") { continue }
            if ($null -eq $signer) {
                if ($entry.Publisher -match "\b($script:Trusted)\b") { continue }
                $reason="Fabricante no reconocido ($($entry.Publisher)); no se pudo comprobar la firma."
            } elseif (-not $signer) { $reason='El programa no tiene una firma valida.'; $marked=$isRegistered }
            else { $reason="Fabricante no reconocido ($($entry.Publisher))." }
        }
        $entry | Add-Member -NotePropertyName Reason -NotePropertyValue $reason -Force
        $entry | Add-Member -NotePropertyName Marked -NotePropertyValue $marked -Force
        $entry
    }
}
# Only Program Files: elsewhere a program without permissions could have replaced the uninstaller.
function Test-ProtectedPath([string]$File) {
    try { $full=[IO.Path]::GetFullPath($File) } catch { return $false }
    foreach ($root in @($env:ProgramFiles,${env:ProgramFiles(x86)})) { if ($root -and $full.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}
# Returns the command for a silent removal, or $null when the program offers none that is safe to run elevated.
function Get-SilentCommand($Entry) {
    if (($Entry.Msi -or $Entry.Uninstall -match '(?i)msiexec') -and ($Entry.Key -match '^\{[0-9A-Fa-f-]{36}\}$')) {
        return @{File=(Join-Path $env:SystemRoot 'System32\msiexec.exe');Arguments="/x $($Entry.Key) /qn /norestart"}
    }
    # A per-user entry can be written without permissions: its command is not run as administrator.
    if ($Entry.PerUser -or -not $Entry.Quiet) { return $null }
    if ($Entry.Quiet -match '^\s*"([^"]+)"\s*(.*)$' -or $Entry.Quiet -match '^\s*(.+?\.exe)\s*(.*)$') {
        $file=$Matches[1]; $arguments=$Matches[2]
        if (Test-ProtectedPath $file) { return @{File=$file;Arguments=$arguments} }
    }
    return $null
}
function Test-EntryPresent($Entry) { return (Test-Path -LiteralPath $Entry.PSPath) }
function Remove-SuspiciousAv {
    $found=@(Find-SuspiciousAv)
    if (-not $found.Count) { Note 'Antivirus sospechosos' 'OK' 'No se encontro ninguno.'; return }
    $list=@($found | ForEach-Object { [pscustomobject]@{Text=$_.Name;Help=$_.Reason;Group='Programas de seguridad a revisar';Checked=$_.Marked;Entry=$_} })
    if (-not (Show-Checklist $list 'ANTIVIRUS SOSPECHOSOS - [X] = se desinstala')) { return }
    foreach ($item in @($list | Where-Object Checked)) {
        $entry=$item.Entry; $command=Get-SilentCommand $entry
        if (-not $command) { Note $entry.Name 'AVISO' 'No tiene desinstalacion silenciosa: quitar a mano desde Configuracion > Aplicaciones.'; continue }
        Say "Desinstalando $($entry.Name)..."
        try {
            $options=@{FilePath=$command.File;Wait=$true;PassThru=$true}
            if ($command.Arguments) { $options.ArgumentList=$command.Arguments }
            $p=Start-Process @options
            if (Test-EntryPresent $entry) { Note $entry.Name 'AVISO' "Sigue instalado (codigo $($p.ExitCode)): reiniciar y repetir, o quitar a mano." }
            elseif ($p.ExitCode -notin @(0,1641,3010)) { Note $entry.Name 'AVISO' "Ya no figura en Aplicaciones, pero devolvio $($p.ExitCode): reiniciar y comprobar." }
            else { Note $entry.Name 'OK' 'Ya no figura en Aplicaciones. Reiniciar para completar.' }
        } catch { Note $entry.Name 'AVISO' ('No se pudo desinstalar: '+$_.Exception.Message) }
    }
}

# -------- automatic chain --------
function New-SafeRestorePoint {
    $key='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'; $name='SystemRestorePointCreationFrequency'
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        $before=(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Measure-Object SequenceNumber -Maximum).Maximum
        $old=(Get-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue).$name
        try {
            New-ItemProperty -LiteralPath $key -Name $name -Value 0 -PropertyType DWord -Force | Out-Null
            Checkpoint-Computer -Description 'TECNOFIX antes de reparar' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        } finally {
            if ($null -eq $old) { Remove-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue }
            else { New-ItemProperty -LiteralPath $key -Name $name -Value $old -PropertyType DWord -Force | Out-Null }
        }
        $after=(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Measure-Object SequenceNumber -Maximum).Maximum
        if ($after -gt $before) { Note 'Punto de restauracion' 'OK' 'Creado.' } else { Note 'Punto de restauracion' 'AVISO' 'No se pudo comprobar que se haya creado.' }
    } catch { Note 'Punto de restauracion' 'AVISO' ('No disponible: '+$_.Exception.Message) }
}
function Invoke-DefenderScan([string]$Type) {
    $mode=Get-DefenderMode
    if ($mode -ne 'Normal') { Note 'Defender' 'AVISO' 'No es el antivirus activo: no se analizo con Defender.'; return }
    try { Update-MpSignature -ErrorAction Stop } catch { Note 'Defender' 'AVISO' 'No se pudieron actualizar las definiciones; se analiza con las que hay.' }
    $start=Get-Date
    try {
        Say "Analisis $(if ($Type -eq 'FullScan') {'completo (puede tardar horas)'} else {'rapido'}) de Defender..."
        Start-MpScan -ScanType $Type -ErrorAction Stop
        $found=@(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -ge $start })
        if ($found.Count) {
            $names=@(Get-MpThreat -ErrorAction SilentlyContinue | Where-Object { @($found.ThreatID) -contains $_.ThreatID } | ForEach-Object ThreatName)
            Note 'Defender' 'AVISO' "Detecciones: $($found.Count) ($($names -join ', ')). Revisar en Seguridad de Windows."
        } else { Note 'Defender' 'OK' 'Analisis terminado sin detecciones nuevas.' }
    } catch { Note 'Defender' 'AVISO' ('El analisis no termino: '+$_.Exception.Message) }
}
function Invoke-Mrt {
    $mrt=Join-Path $env:SystemRoot 'System32\mrt.exe'
    if (-not (Test-Path -LiteralPath $mrt)) { Note 'MSRT' 'AVISO' 'No esta en este equipo (llega con Windows Update).'; return }
    Say 'Herramienta de eliminacion de software malintencionado de Microsoft...'
    try {
        $p=Start-Process -FilePath $mrt -ArgumentList '/Q' -Wait -PassThru
        $log=Join-Path $env:SystemRoot 'debug\mrt.log'
        $where=if (Test-Path -LiteralPath $log) {" Detalle en $log."} else {''}
        if ($p.ExitCode -eq 0) { Note 'MSRT' 'OK' "Sin infecciones informadas.$where" } else { Note 'MSRT' 'AVISO' "Devolvio $($p.ExitCode).$where" }
    } catch { Note 'MSRT' 'AVISO' $_.Exception.Message }
}
# These write to the console themselves; their text is translated, so only the exit code is read.
function Invoke-Dism {
    Say 'DISM: reparando la imagen de Windows (necesita Internet si hay danos)...'
    & (Join-Path $env:SystemRoot 'System32\Dism.exe') /Online /Cleanup-Image /RestoreHealth | Out-Host
    if ($LASTEXITCODE -in @(0,3010)) { Note 'DISM' 'OK' 'Imagen de Windows correcta o reparada.' } else { Note 'DISM' 'AVISO' "Devolvio $LASTEXITCODE." }
}
function Invoke-Sfc {
    Say 'SFC: comprobando los archivos de Windows...'
    & (Join-Path $env:SystemRoot 'System32\sfc.exe') /scannow
    if ($LASTEXITCODE -eq 0) { Note 'SFC' 'OK' 'Terminado. Si aviso de reparaciones, reiniciar.' } else { Note 'SFC' 'AVISO' "Devolvio $LASTEXITCODE; ver CBS.log." }
}
function Invoke-Chkdsk {
    Say 'CHKDSK: revisando el disco sin desconectarlo...'
    & (Join-Path $env:SystemRoot 'System32\chkdsk.exe') $env:SystemDrive /scan | Out-Host
    if ($LASTEXITCODE -eq 0) { Note 'Disco (chkdsk)' 'OK' 'Sin errores.' } else { Note 'Disco (chkdsk)' 'AVISO' "Devolvio ${LASTEXITCODE}: revisar; puede pedir chkdsk /f con reinicio." }
}
function Write-Diagnosis([string]$Desktop) {
    try {
        foreach ($disk in @(Get-PhysicalDisk -ErrorAction Stop)) {
            $c=$null; try { $c=$disk | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
            $more=@()
            if ($c) {
                if ($null -ne $c.Temperature -and $c.Temperature -gt 0) { $more+="$($c.Temperature) C" }
                if ($null -ne $c.Wear) { $more+="desgaste $($c.Wear)%" }
                if ($null -ne $c.PowerOnHours) { $more+="$($c.PowerOnHours) horas" }
                if ($c.ReadErrorsUncorrected) { $more+="$($c.ReadErrorsUncorrected) errores de lectura sin corregir" }
            }
            Note 'Disco' $(if ($disk.HealthStatus -eq 'Healthy' -and -not ($c -and $c.ReadErrorsUncorrected)) {'OK'} else {'AVISO'}) ("$($disk.FriendlyName): $($disk.HealthStatus) $($more -join ', ')")
        }
    } catch { Note 'Disco' 'AVISO' 'No se pudo consultar la salud del disco.' }
    try {
        if (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop).Count) {
            $file=Join-Path $Desktop 'TECNOFIX-bateria.html'
            & (Join-Path $env:SystemRoot 'System32\powercfg.exe') /batteryreport /output $file | Out-Null
            if ($LASTEXITCODE -eq 0) { Note 'Bateria' 'INFO' "Informe en $file (comparar capacidad de diseno y capacidad actual)." } else { Note 'Bateria' 'AVISO' 'No se pudo generar el informe.' }
        }
    } catch { Note 'Bateria' 'AVISO' 'No se pudo consultar.' }
    $since=(Get-Date).AddDays(-30)
    $events=@(Get-WinEvent -FilterHashtable @{LogName='System';Id=41,6008,1001;StartTime=$since} -ErrorAction SilentlyContinue)
    $blue=@($events | Where-Object { $_.Id -eq 1001 -and $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' }).Count
    $power=@($events | Where-Object { $_.Id -eq 41 -and $_.ProviderName -match 'Kernel-Power' }).Count
    $unclean=@($events | Where-Object { $_.Id -eq 6008 }).Count
    Note 'Ultimos 30 dias' $(if ($blue -or $power -or $unclean) {'AVISO'} else {'OK'}) "pantallas azules: $blue; reinicios sin apagado limpio: $power; apagados inesperados: $unclean."
    try {
        $bad=@(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.Status -eq 'Error' })
        if ($bad.Count) { Note 'Dispositivos' 'AVISO' ('Con error: '+(($bad | ForEach-Object { if ($_.FriendlyName) {$_.FriendlyName} else {$_.InstanceId} }) -join '; ')) }
        else { Note 'Dispositivos' 'OK' 'Ninguno con error.' }
    } catch { Note 'Dispositivos' 'AVISO' 'No se pudo consultar.' }
    $memory=Get-WinEvent -FilterHashtable @{LogName='System';ProviderName='Microsoft-Windows-MemoryDiagnostics-Results'} -MaxEvents 1 -ErrorAction SilentlyContinue
    if ($memory) { Note 'Ultima prueba de memoria' 'INFO' "$($memory.TimeCreated.ToString('dd/MM/yyyy')): $($memory.Message)" }
}

# -------- third-party tools: official download, signature check, licence accepted in their own window --------
function New-SafeFolder {
    # New name each time, and only administrators may write: an infected user account cannot swap the file.
    $folder=Join-Path $env:ProgramData ('TECNOFIX-Herramientas-'+[guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $folder | Out-Null
    & (Join-Path $env:SystemRoot 'System32\icacls.exe') $folder /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { Remove-Item -LiteralPath $folder -Recurse -Force; throw 'No se pudo proteger la carpeta de descarga.' }
    return $folder
}
function Invoke-Download([string]$Name,[string]$Url,[string]$Vendor) {
    $folder=$null
    try {
        $folder=New-SafeFolder
        $file=Join-Path $folder ($Name+'.exe')
        Say "Descargando $Name..."
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $progress=$global:ProgressPreference; $global:ProgressPreference='SilentlyContinue'
        try { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $file } finally { $global:ProgressPreference=$progress }
        $signer=Get-Signer $file
        if (-not $signer -or $signer -notmatch "\b$Vendor\b") { Note $Name 'AVISO' 'La descarga no tiene la firma del fabricante: no se ejecuta.'; return }
        Say "Se abre ${Name}: aceptar su licencia y seguir en su ventana. Al cerrarla se continua." Cyan
        Start-Process -FilePath $file -Wait
        Note $Name 'INFO' 'Se ejecuto; el resultado lo muestra el propio programa.'
    } catch { Note $Name 'AVISO' $_.Exception.Message }
    finally { if ($folder) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue } }
}
# explorer.exe opens the page without administrator rights.
function Open-Page([string]$Name,[string]$Url) {
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $Url
    Note $Name 'INFO' 'Se abrio su pagina oficial: descargar e instalar desde el navegador.'
}
# The winget of the user's PATH can be replaced without permissions; the packaged one cannot.
function Get-PackagedWinGet {
    try {
        $package=Get-AppxPackage -Name Microsoft.DesktopAppInstaller -ErrorAction Stop | Sort-Object Version -Descending | Select-Object -First 1
        if ($package) { $file=Join-Path $package.InstallLocation 'winget.exe'; if (Test-Path -LiteralPath $file) { return $file } }
    } catch { }
    return ''
}
function Install-Malwarebytes {
    $winget=Get-PackagedWinGet
    if (-not $winget) { Open-Page 'Malwarebytes' 'https://www.malwarebytes.com/mwb-download'; return }
    & $winget install --id Malwarebytes.Malwarebytes -e --source winget --interactive | Out-Host
    if ($LASTEXITCODE -eq 0) { Note 'Malwarebytes' 'INFO' 'Instalado: abrirlo para analizar. Queda instalado hasta que se quite.' }
    else { Note 'Malwarebytes' 'AVISO' "WinGet devolvio $LASTEXITCODE." }
}
function Get-AutoSteps {
    $step={ param($Id,$Text,$Checked,$Help,$Group) [pscustomobject]@{Id=$Id;Text=$Text;Checked=$Checked;Help=$Help;Group=$Group} }
    & $step 'restore' 'Crear punto de restauracion' $true 'Antes de tocar nada.' 'Revisar, limpiar y reparar'
    & $step 'defender' 'Analisis rapido con Defender' $true 'Actualiza las definiciones primero. Solo si es el antivirus activo.' 'Revisar, limpiar y reparar'
    & $step 'full' 'Analisis completo con Defender (horas)' $false 'En lugar del rapido.' 'Revisar, limpiar y reparar'
    & $step 'mrt' 'Herramienta de Microsoft contra malware (MSRT)' $true 'Puede borrar lo que detecte.' 'Revisar, limpiar y reparar'
    & $step 'rogue' 'Buscar antivirus sospechosos' $true 'Muestra la lista antes de desinstalar.' 'Revisar, limpiar y reparar'
    & $step 'dism' 'Reparar la imagen de Windows (DISM)' $true 'Puede tardar. Usa Internet si hay danos.' 'Revisar, limpiar y reparar'
    & $step 'sfc' 'Reparar archivos de Windows (SFC)' $true '' 'Revisar, limpiar y reparar'
    & $step 'chkdsk' 'Revisar el disco (chkdsk /scan)' $true 'No reinicia.' 'Revisar, limpiar y reparar'
    & $step 'diagnosis' 'Informe del equipo' $true 'Disco, bateria, pantallas azules, dispositivos y memoria.' 'Revisar, limpiar y reparar'
    $personal='Licencia gratuita solo para uso personal: se acepta en la ventana del programa.'
    & $step 'eset' 'ESET Online Scanner' $false $personal 'Segunda opinion (terceros)'
    & $step 'kvrt' 'Kaspersky Virus Removal Tool' $false $personal 'Segunda opinion (terceros)'
    & $step 'adw' 'Malwarebytes AdwCleaner (publicidad y barras)' $false $personal 'Segunda opinion (terceros)'
    & $step 'mbam' 'Malwarebytes (queda instalado)' $false $personal 'Segunda opinion (terceros)'
    & $step 'drweb' 'Dr.Web CureIt! (abre la pagina)' $false 'Pide aceptar sus condiciones en la web.' 'Segunda opinion (terceros)'
    & $step 'panda' 'Panda antivirus gratuito (abre la pagina)' $false 'Es un antivirus completo: reemplaza a Defender mientras este instalado.' 'Segunda opinion (terceros)'
}
function Invoke-Auto {
    $steps=@(Get-AutoSteps)
    if (-not (Show-Checklist $steps 'MANTENIMIENTO AUTOMATICO - [X] = se hace')) { return }
    $ids=@($steps | Where-Object Checked | ForEach-Object Id)
    if (-not $ids.Count) { return }
    $script:Report=@()
    $desktop=Get-Desktop
    if ($ids -contains 'restore') { New-SafeRestorePoint }
    if ($ids -contains 'full') { Invoke-DefenderScan 'FullScan' } elseif ($ids -contains 'defender') { Invoke-DefenderScan 'QuickScan' }
    if ($ids -contains 'mrt') { Invoke-Mrt }
    if ($ids -contains 'rogue') { Remove-SuspiciousAv }
    if ($ids -contains 'dism') { Invoke-Dism }
    if ($ids -contains 'sfc') { Invoke-Sfc }
    if ($ids -contains 'chkdsk') { Invoke-Chkdsk }
    if ($ids -contains 'diagnosis') { Write-Diagnosis $desktop }
    # Last: a resident antivirus would switch Defender off before its scan.
    if ($ids -contains 'eset') { Invoke-Download 'ESET Online Scanner' 'https://download.eset.com/com/eset/tools/online_scanner/latest/esetonlinescanner.exe' 'ESET' }
    if ($ids -contains 'kvrt') { Invoke-Download 'Kaspersky Virus Removal Tool' 'https://devbuilds.s.kaspersky-labs.com/devbuilds/KVRT/latest/full/KVRT.exe' 'Kaspersky' }
    if ($ids -contains 'adw') { Invoke-Download 'AdwCleaner' 'https://adwcleaner.malwarebytes.com/adwcleaner?channel=release' 'Malwarebytes' }
    if ($ids -contains 'mbam') { Install-Malwarebytes }
    if ($ids -contains 'drweb') { Open-Page 'Dr.Web CureIt!' 'https://free.drweb.com/download+cureit+free/' }
    if ($ids -contains 'panda') { Open-Page 'Panda' 'https://www.pandasecurity.com/es/homeusers/free-antivirus/' }
    $av=@(Get-AvProducts | ForEach-Object displayName | Select-Object -Unique)
    Note 'Antivirus registrados' $(if ($av.Count) {'INFO'} else {'AVISO'}) $(if ($av.Count) {$av -join ', '} else {'No se pudo saber cual esta activo: comprobar en Seguridad de Windows.'})
    $file=Join-Path $desktop 'TECNOFIX-revision.txt'
    try {
        @("TECNOFIX - revision del equipo $((Get-Date).ToString('dd/MM/yyyy HH:mm'))")+$script:Report | Set-Content -LiteralPath $file -Encoding UTF8
        Say "Informe guardado en $file" Cyan
    } catch { Say 'No se pudo guardar el informe.' Yellow }
}

# -------- options that restart the PC --------
function Show-BitLockerWarning {
    try {
        $volume=Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -ErrorAction Stop | Where-Object { $_.DriveLetter -eq $env:SystemDrive }
        if ($volume -and $volume.ProtectionStatus -eq 1) { Say 'El disco esta cifrado con BitLocker: tener a mano la clave de recuperacion antes de seguir.' Yellow }
    } catch { }
}
function Start-OfflineScan {
    if ((Get-DefenderMode) -ne 'Normal') { Say 'Defender no es el antivirus activo: el analisis sin conexion no esta disponible.' Yellow; return }
    Say 'El equipo se reinicia enseguida y analiza antes de abrir Windows. Guardar los trabajos abiertos.' Yellow
    Show-BitLockerWarning
    if (Confirm-Action 'Reiniciar y analizar ahora') { Start-MpWDOScan }
}
function Start-MemoryTest {
    Say 'Se abre el Diagnostico de memoria de Windows: elegir cuando reiniciar. El resultado aparece en el informe de la revision.'
    Show-BitLockerWarning
    if (Confirm-Action 'Abrirlo') { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\mdsched.exe') }
}
function Reset-Network {
    Say 'Reinicia la pila de red (Winsock y TCP/IP) y la cache DNS. Se pierden las IP fijas y puede haber que reinstalar una VPN.' Yellow
    if (-not (Confirm-Action 'Restablecer la red')) { return }
    $netsh=Join-Path $env:SystemRoot 'System32\netsh.exe'
    $codes=@()
    & $netsh winsock reset | Out-Host; $codes+=$LASTEXITCODE
    & $netsh int ip reset | Out-Host; $codes+=$LASTEXITCODE
    & (Join-Path $env:SystemRoot 'System32\ipconfig.exe') /flushdns | Out-Host; $codes+=$LASTEXITCODE
    if (@($codes | Where-Object { $_ -ne 0 }).Count) { Say 'Alguna parte informo un error (ver arriba).' Yellow } else { Say 'Red restablecida.' Green }
    if (Confirm-Action 'Reiniciar ahora para terminar') { & (Join-Path $env:SystemRoot 'System32\shutdown.exe') /r /t 5 }
}
function Start-Recovery {
    & (Join-Path $env:SystemRoot 'System32\reagentc.exe') /info | Out-Host
    Say 'El equipo se reinicia en el menu de recuperacion (reparar inicio, restaurar, simbolo del sistema). Guardar los trabajos abiertos.' Yellow
    Show-BitLockerWarning
    if (Confirm-Action 'Reiniciar en recuperacion ahora') { & (Join-Path $env:SystemRoot 'System32\shutdown.exe') /r /o /t 0 }
}

$script:Report=@()
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$script:Sid=if ($UserSid -match '^S-1-[0-9-]+$') {$UserSid} else {$identity.User.Value}
if ($ListOnly) {
    Say "Defender: $(Get-DefenderMode) | Antivirus registrados: $((@(Get-AvProducts | ForEach-Object displayName | Select-Object -Unique)) -join ', ')"
    $found=@(Find-SuspiciousAv)
    if (-not $found.Count) { Say 'Antivirus sospechosos: ninguno.' Green }
    foreach ($f in $found) { Say ("{0} {1} - {2}" -f $(if ($f.Marked) {'[X]'} else {'[ ]'}),$f.Name,$f.Reason) }
    return
}
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd -UserSid '+$identity.User.Value) -Verb RunAs -Wait -PassThru
        exit $p.ExitCode
    } catch { Say 'No se concedieron permisos de administrador.' Red; if ($PauseAtEnd) { [void](Read-Host 'Enter para volver') }; exit 1 }
}
. (Join-Path $PSScriptRoot 'tecnofix-lista.ps1')
$items=@(
    @{Id='auto';Text='AUTOMATICO: revisar, limpiar y reparar';Help='Lista marcada de pasos. No reinicia. Deja un informe en el Escritorio.'},
    @{Id='rogue';Text='Quitar antivirus sospechosos';Help='Busca programas de seguridad de origen dudoso y los desinstala en silencio, previa lista.'},
    @{Id='offline';Text='Analisis sin conexion de Defender (reinicia)';Help='Para malware que no sale con Windows abierto.'},
    @{Id='memory';Text='Probar la memoria (reinicia)';Help='Diagnostico de memoria de Windows.'},
    @{Id='network';Text='Restablecer la red';Help='Winsock, TCP/IP y DNS.'},
    @{Id='recovery';Text='Reiniciar en recuperacion (reinicia)';Help='Reparar inicio, restaurar sistema y demas opciones de WinRE.'}
) | ForEach-Object { [pscustomobject]$_ }
$position=0
while ($true) {
    $choice=Show-Menu $items 'MALWARE, DIAGNOSTICO Y RECUPERACION' $position
    if (-not $choice) { break }
    $position=[array]::IndexOf(@($items | ForEach-Object Id),$choice)
    try {
        switch ($choice) {
            'auto' { Invoke-Auto }
            'rogue' { Remove-SuspiciousAv }
            'offline' { Start-OfflineScan }
            'memory' { Start-MemoryTest }
            'network' { Reset-Network }
            'recovery' { Start-Recovery }
        }
    } catch { Say ('Error: '+$_.Exception.Message) Red }
    [void](Read-Host "`nEnter para volver")
}
