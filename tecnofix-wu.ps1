# TECNOFIX - diagnostico y reparacion de Windows Update (Windows 10/11). Independiente del postinstalador.
[CmdletBinding()]
param([switch]$PauseAtEnd)
$ErrorActionPreference='Stop'
$script:Root=Join-Path $env:ProgramData 'TECNOFIX-WU'
$script:WaaSKey='HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WaaSAssessment'
$script:Reg=Join-Path $env:SystemRoot 'System32\reg.exe'

function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }
function Ask([string]$Text) { (Read-Host "$Text [S/N, Enter=N]") -match '^[sS]$' }
function Invoke-Reg([string[]]$Arguments) {
    # reg.exe writes to stderr on failure; only its exit code decides.
    $ErrorActionPreference='Continue'
    & $script:Reg @Arguments 2>&1 | ForEach-Object { Say "  reg: $_" }
    return $LASTEXITCODE
}
function Test-PendingReboot {
    foreach ($key in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending','HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')) {
        if (Test-Path -LiteralPath $key) { return $true }
    }
    return $false
}
function Search-Updates {
    $search=(New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
    $titles=@(for ($i=0; $i -lt $search.Updates.Count; $i++) { $search.Updates.Item($i).Title })
    # ResultCode 2 = succeeded. Zero updates means nothing otherwise.
    [pscustomobject]@{Complete=([int]$search.ResultCode -eq 2);ResultCode=[int]$search.ResultCode;Titles=$titles}
}
function Show-Diagnosis {
    $os=Get-CimInstance Win32_OperatingSystem
    $cv=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build=[int]$os.BuildNumber
    Say "`n--- Sistema ---" Cyan
    Say "$($os.Caption) $($cv.DisplayVersion) | compilacion $build.$($cv.UBR)"
    Say "`n--- Ultimas actualizaciones instaladas ---" Cyan
    # Get-HotFix InstalledOn throws on some locales; the raw WMI text is shown instead.
    try { Get-CimInstance Win32_QuickFixEngineering | Sort-Object HotFixID -Descending | Select-Object -First 10 HotFixID,Description,@{n='Instalada';e={$_.CimInstanceProperties['InstalledOn'].Value}} | Format-Table -AutoSize | Out-Host }
    catch { Say "No se pudieron listar: $($_.Exception.Message)" Yellow }
    Say '--- Servicios ---' Cyan
    foreach ($s in Get-Service -Name wuauserv,BITS) { Say "$($s.Name): $($s.Status), inicio $($s.StartType)" }
    if ($build -lt 22000) {
        Say "`n--- ESU ---" Cyan
        try {
            $esu=@(Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' | Where-Object { "$($_.Name) $($_.Description)" -match 'ESU' })
            if (-not $esu.Count) { Say 'No se ve una clave ESU instalada. La ESU de consumidor se comprueba en Configuracion > Windows Update.' Yellow }
            foreach ($p in $esu) { Say ("{0}: {1}" -f $p.Name,$(if ($p.LicenseStatus -eq 1) {'con licencia'} else {"sin activar (estado $($p.LicenseStatus))"})) }
        } catch { Say "No se pudo consultar: $($_.Exception.Message)" Yellow }
    }
    Say "`n--- WaaSAssessment\Cache ---" Cyan
    $cache=Get-ItemProperty -LiteralPath "Registry::$($script:WaaSKey)\Cache" -ErrorAction SilentlyContinue
    if ($cache) { foreach ($n in @('UpToDateStatus','UpToDateImpact','UpToDateDays')) { Say "$n = $($cache.$n)" }; Say 'Estos valores por si solos no indican un dano.' }
    else { Say 'La clave no existe (Windows la regenera).' }
    Say "`nReinicio pendiente: $(if (Test-PendingReboot) {'SI'} else {'no'})"
    Say "`nBuscando actualizaciones pendientes (puede tardar)..." Cyan
    try {
        $r=Search-Updates
        if (-not $r.Complete) { Say "La busqueda NO termino bien (codigo $($r.ResultCode)): no se puede saber si faltan actualizaciones." Red }
        elseif (-not $r.Titles.Count) { Say 'Busqueda correcta: 0 actualizaciones de software pendientes.' Green }
        else { Say "Pendientes: $($r.Titles.Count)" Yellow; foreach ($t in $r.Titles) { Say "  - $t" } }
    } catch { Say "La busqueda fallo: $($_.Exception.Message)" Red }
}
function Reset-Distribution {
    Say "`nRestablecimiento convencional: detiene Windows Update y BITS y renombra SoftwareDistribution." Yellow
    Say 'El historial de actualizaciones que muestra Configuracion se vacia. No desinstala nada.' Yellow
    if (Test-PendingReboot) { Say 'Hay un reinicio pendiente: reiniciar primero.' Red; return }
    Say 'Comprobando si Windows Update responde (puede tardar)...'
    try { if ((Search-Updates).Complete) { Say 'Windows Update busca correctamente: el restablecimiento probablemente no haga falta.' Yellow } }
    catch { Say "La busqueda falla: $($_.Exception.Message)" Yellow }
    if (-not (Ask 'Continuar')) { return }
    $folder=Join-Path $env:SystemRoot 'SoftwareDistribution'
    $new='SoftwareDistribution.old-'+(Get-Date -Format 'yyyyMMdd-HHmmss')
    try {
        foreach ($s in @('wuauserv','BITS')) { Stop-Service -Name $s -Force; (Get-Service -Name $s).WaitForStatus('Stopped',[TimeSpan]::FromSeconds(60)) }
        if (Test-Path -LiteralPath $folder) { Rename-Item -LiteralPath $folder -NewName $new; Say "Renombrada a $new" Green }
        else { Say 'No existe SoftwareDistribution; no hay nada que renombrar.' Yellow }
    } finally {
        # The services are started again whatever happened above.
        foreach ($s in @('wuauserv','BITS')) { try { Start-Service -Name $s } catch { Say "No se pudo iniciar ${s}: $($_.Exception.Message)" Red } }
    }
    if (@(Get-Service wuauserv,BITS | Where-Object { $_.Status -ne 'Running' }).Count) { Say 'Quedo algun servicio detenido. Reiniciar Windows y volver a diagnosticar (opcion 1).' Yellow; return }
    Say 'Listo. Reiniciar y volver a diagnosticar (opcion 1).' Green
}
function Repair-WaaS {
    Say "`nReparacion AVANZADA para el aviso 'Faltan correcciones importantes de seguridad y calidad'" Yellow
    Say 'cuando el equipo ya esta al dia. No es una solucion oficial de Microsoft.' Yellow
    Say 'Comprobando primero que no falte nada (puede tardar)...'
    $r=Search-Updates
    if (-not $r.Complete) { Say "La busqueda no termino bien (codigo $($r.ResultCode)). No se modifica nada." Red; return }
    if ($r.Titles.Count) { Say "Hay $($r.Titles.Count) actualizaciones pendientes: instalarlas primero. No se modifica nada." Red; foreach ($t in $r.Titles) { Say "  - $t" }; return }
    if (Test-PendingReboot) { Say 'Hay un reinicio pendiente: reiniciar y volver a mirar el aviso. No se modifica nada.' Red; return }
    if (-not (Test-Path -LiteralPath "Registry::$($script:WaaSKey)")) { Say 'La clave WaaSAssessment no existe. No hay nada que reparar.' Yellow; return }
    if ((Read-Host 'Escribir REPARAR para respaldar y eliminar la clave WaaSAssessment, o Enter para salir') -cne 'REPARAR') { return }
    $backup=Join-Path $script:Root ('WaaSBackup-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.reg')
    $code=Invoke-Reg @('export',$script:WaaSKey,$backup,'/y')
    if ($code -ne 0 -or -not (Test-Path -LiteralPath $backup) -or (Get-Item -LiteralPath $backup).Length -eq 0) { Say 'No se pudo respaldar. No se modifica nada.' Red; return }
    Say "Respaldo: $backup" Green
    $code=Invoke-Reg @('delete',$script:WaaSKey,'/f')
    if ($code -ne 0) { Say "No se pudo eliminar la clave (codigo $code). Puede restaurarse el respaldo con la opcion 4." Red; return }
    Say 'Clave eliminada. Despues de reiniciar, comprobar el aviso en Windows Update y usar la opcion 1.' Green
    if (Ask 'Reiniciar ahora (guardar antes los documentos abiertos)') { Restart-Computer }
}
function Restore-WaaS {
    $backups=@(Get-ChildItem -LiteralPath $script:Root -Filter 'WaaSBackup-*.reg' | Sort-Object Name -Descending)
    if (-not $backups.Count) { Say 'No hay respaldos de WaaSAssessment.' Yellow; return }
    for ($i=0; $i -lt $backups.Count; $i++) { Say "  $($i+1). $($backups[$i].Name)" }
    $n=Read-Host 'Numero de respaldo a restaurar, o Enter para salir'
    if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $backups.Count) { return }
    # Only a file that touches nothing but that key is imported.
    $keys=@(Get-Content -LiteralPath $backups[[int]$n-1].FullName | Where-Object { $_ -match '^\s*\[' })
    $inside='^\[-?'+[regex]::Escape(($script:WaaSKey -replace '^HKLM\\','HKEY_LOCAL_MACHINE\'))+'(\\[^\]]*)?\]\s*$'
    if (-not $keys.Count -or @($keys | Where-Object { $_ -notmatch $inside }).Count) { Say 'El archivo modifica otras claves; no se importa.' Red; return }
    if ((Invoke-Reg @('import',$backups[[int]$n-1].FullName)) -eq 0) { Say 'Respaldo restaurado. Reiniciar.' Green } else { Say 'No se pudo restaurar.' Red }
}

$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd') -Verb RunAs -Wait -PassThru
        exit $p.ExitCode
    } catch { Say "No se pudo elevar: $($_.Exception.Message)" Red; exit 2 }
}
# A click inside the window would otherwise pause the script (QuickEdit).
$consoleMode=$null
try {
    Add-Type -Namespace Tecnofix -Name Term -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int id); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint mode); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint mode);'
    $mode=[uint32]0; $consoleIn=[Tecnofix.Term]::GetStdHandle(-10)
    if ([Tecnofix.Term]::GetConsoleMode($consoleIn,[ref]$mode) -and [Tecnofix.Term]::SetConsoleMode($consoleIn,[uint32](([int64]$mode -band -65) -bor 128))) { $consoleMode=$mode }
} catch {}
$exitCode=0
try {
    if (-not (Test-Path -LiteralPath $script:Root)) { New-Item -ItemType Directory -Path $script:Root | Out-Null }
    # Backups are later imported as administrator, so only administrators may write here.
    & (Join-Path $env:SystemRoot 'System32\icacls.exe') $script:Root /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo proteger la carpeta de respaldos.' }
    Start-Transcript -LiteralPath (Join-Path $script:Root ('Reparacion-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.log')) | Out-Null
    while ($true) {
        Say "`n=== TECNOFIX - Windows Update ===" Cyan
        Say '  1. Diagnostico (no cambia nada)'
        Say '  2. Restablecimiento convencional (SoftwareDistribution)'
        Say "  3. Avanzado: reparar aviso 'Faltan correcciones importantes' (WaaSAssessment)"
        Say '  4. Restaurar respaldo de WaaSAssessment'
        Say '  0. Volver'
        $choice=Read-Host 'Selecciona una opcion'
        if ($choice -eq '0') { break }
        try {
            if ($choice -in @('2','3','4') -and (Test-Path -LiteralPath (Join-Path $env:ProgramData 'TECNOFIX-PostInstall\Activo.clixml'))) { Say 'Hay un postinstalado pendiente: terminarlo (opcion 10) o cancelarlo (11) antes de reparar.' Red; continue }
            switch ($choice) { '1' { Show-Diagnosis } '2' { Reset-Distribution } '3' { Repair-WaaS } '4' { Restore-WaaS } }
        } catch { Say "ERROR: $($_.Exception.Message)" Red; $exitCode=1 }
    }
    Say "Registro y respaldos: $script:Root"
    Stop-Transcript | Out-Null
} catch {
    Say "ERROR: $($_.Exception.Message)" Red; $exitCode=1
    if ($PauseAtEnd) { [void](Read-Host 'Enter para cerrar esta ventana') }
}
exit $exitCode
