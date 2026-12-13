#requires -Version 5.1
# TECNOFIX 1.7 - interactive console launcher. No system changes in this menu.
$ErrorActionPreference = 'Stop'
$engine = Join-Path $PSScriptRoot 'tecnofix.ps1'
$exe = Join-Path $PSHOME 'powershell.exe'
# A click inside the window would otherwise pause the script (QuickEdit).
$consoleMode=$null
try {
    Add-Type -Namespace Tecnofix -Name Term -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int id); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint mode); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint mode);'
    $mode=[uint32]0; $consoleIn=[Tecnofix.Term]::GetStdHandle(-10)
    if ([Tecnofix.Term]::GetConsoleMode($consoleIn,[ref]$mode) -and [Tecnofix.Term]::SetConsoleMode($consoleIn,[uint32](([int64]$mode -band -65) -bor 128))) { $consoleMode=$mode }
} catch {}
function Choose([string]$Prompt, [string[]]$Allowed, [string]$Default='') {
    while ($true) {
        $v = (Read-Host $Prompt).Trim()
        if ($v -eq '' -and $Default -ne '') { $v = $Default }
        if ($Allowed -contains $v) { return $v }
        Write-Host 'Opcion no valida.' -ForegroundColor Yellow
    }
}
function Yes([string]$Prompt, [bool]$Default=$false) {
    $d = if ($Default) {'S'} else {'N'}
    return ((Choose "$Prompt [S/N, Enter=$d]" @('S','N') $d) -eq 'S')
}
function Office-Options {
    Write-Host 'Office: 1 LTSC ProPlus | 2 LTSC Standard | 3 LibreOffice | 4 Ninguno'
    $o = Choose 'Edicion [Enter=1]' @('1','2','3','4') '1'
    switch ($o) { '1' {$product='ProPlus'} '2' {$product='Standard'} '3' {$product='LibreOffice'} '4' {$product='None'} }
    $a = @('-Office',$product)
    if ($product -in @('ProPlus','Standard')) {
        Write-Host 'Arquitectura: 1 Predeterminada (64 bits) | 2 32 bits | 3 64 bits'
        $b = Choose 'Arquitectura [Enter=1]' @('1','2','3') '1'
        if ($b -eq '2') { $a += @('-OfficeBits','32') }
        if ($b -eq '3') { $a += @('-OfficeBits','64') }
        Write-Host 'Idioma: 1 Automatico | 2 Igual que Windows | 3 Espanol (Espana) | 4 Espanol (Mexico)'
        $l = Choose 'Idioma [Enter=1]' @('1','2','3','4') '1'
        if ($l -eq '2') { $a += @('-OfficeLanguage','MatchOS') }
        if ($l -eq '3') { $a += @('-OfficeLanguage','es-es') }
        if ($l -eq '4') { $a += @('-OfficeLanguage','es-mx') }
        Write-Host 'LTSC requiere licencia de volumen valida; no incluye activacion.' -ForegroundColor Yellow
    }
    return $a
}
function Read-FilePath([string]$Prompt) {
    while ($true) {
        $p = (Read-Host $Prompt).Trim().Trim('"')
        if (-not $p) { return '' }
        if ($p -notmatch '"' -and [IO.Path]::IsPathRooted($p)) { return $p }
        Write-Host 'Escribi una ruta absoluta, o Enter para cancelar.' -ForegroundColor Yellow
    }
}
function Custom-Options {
    $a=@()
    if (-not (Yes 'Instalar Chrome, Sumatra PDF, VLC y 7-Zip' $true)) { $a += '-SkipApps' }
    $officeArgs = @(Office-Options); $a += $officeArgs
    if ($officeArgs -contains 'ProPlus' -or $officeArgs -contains 'Standard') {
        if (Yes 'Usar ODT local en lugar de descargarlo') {
            $p=Read-FilePath 'Ruta completa al ODT oficial (.exe); Enter = descarga automatica'
            if ($p) { $a += @('-OdtPath',$p) }
        }
    }
    if (Yes 'Quitar programas preinstalados y Microsoft 365 de fabrica' $true) { $a += '-RemoveBloat' }
    if (-not (Yes 'Buscar e instalar actualizaciones de Windows' $true)) { $a += '-SkipUpdates' }
    elseif (-not (Yes 'Incluir controladores (sin BIOS/firmware)' $true)) { $a += '-SkipDrivers' }
    if (Yes 'Aplicar optimizaciones' $true) {
        Write-Host 'OneDrive: 1 Desinstalar y quitar integracion | 2 Conservar'
        $o=Choose 'OneDrive [Enter=1]' @('1','2') '1'
        if ($o -eq '2') { $a += '-KeepOneDrive' }
        if (Yes 'Conservar Xbox y captura de juegos') { $a += '-KeepXbox' }
        if (Yes 'Conservar animaciones y efectos visuales') { $a += '-KeepAnimations' }
        if (Yes 'Conservar entradas conocidas de inicio') { $a += '-KeepStartup' }
        if (Yes 'Conservar segundo plano de Edge y Chrome') { $a += '-KeepBrowserBackground' }
    } else { $a += '-SkipOptimization' }
    if (-not (Yes 'Limpiar archivos temporales antiguos' $true)) { $a += '-SkipCleanup' }
    if (Yes 'Solo simular, sin cambios') { $a += '-Preview' }
    return $a
}
if (-not (Test-Path -LiteralPath $engine -PathType Leaf)) { throw 'No se encontro tecnofix.ps1. Extraer todo el ZIP.' }
function Optimization-Options {
    $catalog=@(& $engine -ListTweaks)
    Write-Host '1 Conservadora (lo mas importante) | 2 Intermedia (recomendada) | 3 Total (todo) | 4 Elegir una por una | 0 Volver'
    $c=Choose 'Nivel [Enter=2]' @('0','1','2','3','4') '2'
    if ($c -eq '0') { return @() }
    $ids=@()
    if ($c -eq '4') {
        . (Join-Path $PSScriptRoot 'tecnofix-lista.ps1')
        # Starts with the recommended level marked.
        $list=@($catalog | ForEach-Object { [pscustomobject]@{Text=$_.Name;Group='';Checked=($_.Rank -le 2);Help=$_.Explain;Id=$_.Id} })
        if (-not (Show-Checklist $list 'OPTIMIZACIONES - [X] = se aplica')) { return @() }
        $ids=@($list | Where-Object Checked | ForEach-Object Id)
    } else {
        $chosen=@($catalog | Where-Object { $_.Rank -le [int]$c })
        Write-Host 'Se va a aplicar:' -ForegroundColor Cyan
        foreach ($t in $chosen) { Write-Host " - $($t.Name): $($t.Explain)" }
        $ids=@($chosen | ForEach-Object Id)
    }
    if ($ids -contains 'onedrive') {
        . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
        # On a customer PC with a linked account the default is to keep it.
        if ((Test-OneDriveInstalled) -and (Test-OneDriveLinked) -and -not (Yes 'OneDrive tiene una cuenta vinculada. Quitarlo igual')) { $ids=@($ids | Where-Object { $_ -ne 'onedrive' }) }
    }
    if (-not $ids.Count) { Write-Host 'No se eligio ninguna.' -ForegroundColor Yellow; return @() }
    $a=@('-SkipApps','-Office','None','-SkipUpdates','-Tweaks',($ids -join ','))
    if (-not @($ids | Where-Object { $_ -ne 'temporales' }).Count) { $a += '-SkipOptimization' }
    return $a
}
function Maintenance-Options {
    $a=@('-SkipApps','-Office','None','-SkipUpdates','-Level','Intermedia')
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    if ((Test-OneDriveInstalled) -and (Test-OneDriveLinked)) { Write-Host 'OneDrive tiene una cuenta vinculada: se conserva.' -ForegroundColor Yellow; $a += '-KeepOneDrive' }
    return $a
}
function Pending-Options {
    Write-Host 'Revisando el equipo (la busqueda de actualizaciones puede tardar)...' -ForegroundColor Cyan
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    $plan=@(Get-TecnofixPlan)
    foreach ($item in $plan) {
        $mark=if ($item.Listo) {'LISTO    '} else {'PENDIENTE'}
        Write-Host ("  {0}  {1,-32} {2}" -f $mark,$item.Paso,$item.Detalle) -ForegroundColor $(if ($item.Listo) {'Green'} else {'Yellow'})
    }
    $todo=@($plan | Where-Object { -not $_.Listo })
    if (-not $todo.Count) { Write-Host 'No queda nada pendiente.' -ForegroundColor Green; return @() }
    $a=@()
    $apps=@($todo | Where-Object Key -eq 'App' | ForEach-Object Id)
    if ($apps.Count) { $a += @('-AppList',($apps -join ',')) } else { $a += '-SkipApps' }
    if ($todo.Key -contains 'Office') { $a += @(Office-Options) } else { $a += @('-Office','None') }
    if ($todo.Key -notcontains 'Updates') { $a += '-SkipUpdates' }
    $removeOneDrive=$false; $optimize=$false
    $pendingOpt=$plan | Where-Object Key -eq 'Optimization'
    if (-not $pendingOpt.Listo) { $optimize=Yes "Aplicar optimizaciones ($($pendingOpt.Detalle))" $true }
    $od=$plan | Where-Object Key -eq 'OneDrive'
    if (-not $od.Listo) {
        # On a customer PC with a linked account the default is to keep it.
        $removeOneDrive=Yes "Quitar OneDrive y su integracion ($($od.Detalle))" ($od.Detalle -notmatch 'vinculada')
    }
    if (-not $optimize -and -not $removeOneDrive) { $a += '-SkipOptimization' }
    elseif (-not $removeOneDrive) { $a += '-KeepOneDrive' }
    if (-not $optimize -and $removeOneDrive) { $a += @('-Tweaks',$(if ($todo.Key -contains 'Cleanup') {'onedrive,temporales'} else {'onedrive'})) }
    if ($todo.Key -notcontains 'Cleanup') { $a += '-SkipCleanup' }
    if (-not $apps.Count -and $a -contains 'None' -and $a -contains '-SkipUpdates' -and $a -contains '-SkipOptimization' -and $a -contains '-SkipCleanup') {
        Write-Host 'No se eligio nada para ejecutar.' -ForegroundColor Yellow; return @()
    }
    return $a
}
function Program-Options {
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    $apps=@(Get-TecnofixApps); $names=Get-InstalledNames
    for ($i=0; $i -lt $apps.Count; $i++) {
        $found=@($names | Where-Object { $_ -match $apps[$i].Match }).Count
        Write-Host ("  {0}. {1}{2}" -f ($i+1),$apps[$i].Name,$(if ($found) {'  (instalado: se actualiza si hay version nueva)'} else {''}))
    }
    Write-Host '  5. LibreOffice'
    Write-Host '  6. Microsoft Office LTSC'
    $text=Read-Host 'Numeros separados por coma (ej. 1,4), Enter para volver'
    $picked=@($text -split '[,\s]+' | Where-Object { $_ -match '^[1-6]$' } | Select-Object -Unique)
    if (-not $picked.Count) { return @() }
    if ($picked -contains '5' -and $picked -contains '6') { Write-Host 'Elegir Office o LibreOffice, no ambos.' -ForegroundColor Red; return @() }
    $ids=@($picked | Where-Object { [int]$_ -le 4 } | ForEach-Object { $apps[[int]$_-1].Id })
    $a=@()
    if ($ids.Count) { $a += @('-AppList',($ids -join ',')) } else { $a += '-SkipApps' }
    if ($picked -contains '5') { $a += @('-Office','LibreOffice') }
    elseif ($picked -contains '6') { $a += @(Office-Options) }
    else { $a += @('-Office','None') }
    $a += @('-SkipOptimization','-SkipCleanup','-SkipUpdates')
    return $a
}
while ($true) {
    Clear-Host
    Write-Host '========================================================' -ForegroundColor Cyan
    Write-Host '          TECNOFIX POSTINSTALL 1.7 | Windows 10/11' -ForegroundColor Cyan
    Write-Host '========================================================' -ForegroundColor Cyan
    Write-Host '  1. Instalacion completa (Office 64 bits por defecto)'
    Write-Host '  2. Instalacion completa para equipos modestos (Office 32 bits)'
    Write-Host '  3. Personalizar todas las opciones'
    Write-Host '  4. Solo Windows Update'
    Write-Host '  5. Solo optimizacion y limpieza'
    Write-Host '  6. Solo instalar aplicaciones y Office'
    Write-Host '  7. Solo limpieza de temporales'
    Write-Host '  8. Simulacion completa (sin cambios)'
    Write-Host '  9. Restaurar configuracion respaldada'
    Write-Host ' 10. Reanudar intervencion pendiente manualmente'
    Write-Host ' 11. Cancelar reanudacion pendiente'
    Write-Host ' 12. Diagnosticar o reparar Windows Update'
    Write-Host ' 13. Completar solo lo pendiente (revisa el equipo primero)'
    Write-Host ' 14. Instalar programas sueltos (mantenimiento)'
    Write-Host ' 15. Licencias: ver estado o ingresar una clave propia'
    Write-Host ' 16. Optimizaciones por nivel o una por una'
    Write-Host ' 17. Programas predeterminados'
    Write-Host ' 18. Mantenimiento completo: elegir que quitar y optimizar'
    Write-Host ' 19. Borrar rastros de TECNOFIX en este equipo'
    Write-Host ' 20. Solo quitar programas (lista marcada)'
    Write-Host '  0. Salir'
    Write-Host '--------------------------------------------------------'
    $selection = Choose 'Selecciona una opcion' @('0','1','2','3','4','5','6','7','8','9','10','11','12','13','14','15','16','17','18','19','20')
    if ($selection -eq '0') {
        if ($null -ne $consoleMode) { $null=[Tecnofix.Term]::SetConsoleMode($consoleIn,$consoleMode) }
        exit 0
    }
    if ($selection -in @('12','15','17','19','20')) {
        $file=@{'12'='tecnofix-wu.ps1';'15'='tecnofix-licencias.ps1';'17'='tecnofix-predeterminados.ps1';'19'='tecnofix-borrar.ps1';'20'='tecnofix-bloatware.ps1'}[$selection]
        $tool=Join-Path $PSScriptRoot $file
        $extra=@(); if ($selection -eq '17') { $extra=@('-OpenSettings','-PauseAtEnd') }; if ($selection -in @('19','20')) { $extra=@('-PauseAtEnd') }
        if (Test-Path -LiteralPath $tool) { & $exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $tool @extra }
        else { Write-Host "Falta ${file}: copiar la carpeta completa." -ForegroundColor Red; [void](Read-Host 'Enter para volver al menu') }
        # The cleanup removed this program: close the menu.
        if ($selection -eq '19' -and $LASTEXITCODE -eq 10) { exit 0 }
        continue
    }
    $runArgs = @()
    switch ($selection) {
        '1' { $runArgs=@('-Office','ProPlus','-OfficeBits','64','-RemoveBloat') }
        '2' { $runArgs=@('-Office','ProPlus','-OfficeBits','32','-RemoveBloat') }
        '3' { $runArgs=@(Custom-Options) }
        '4' { $runArgs=@('-UpdatesOnly') }
        '5' { $runArgs=@('-SkipApps','-Office','None','-SkipUpdates') }
        '6' { $runArgs=@(Office-Options) + @('-SkipOptimization','-SkipCleanup','-SkipUpdates') }
        '7' { $runArgs=@('-SkipApps','-Office','None','-SkipUpdates','-SkipOptimization') }
        '8' { $runArgs=@('-Preview','-RemoveBloat') }
        '10' { $runArgs=@('-Resume') }
        '13' { $runArgs=@(Pending-Options) }
        '14' { $runArgs=@(Program-Options) }
        '16' { $runArgs=@(Optimization-Options) }
        '18' { $runArgs=@(Maintenance-Options) }
        '11' { $runArgs=@('-CancelResume') }
        '9' {
            Write-Host '1 Todos los respaldos pendientes | 2 Elegir ruta de Cambios.clixml | 0 Volver'
            $r=Choose 'Respaldo [Enter=1]' @('0','1','2') '1'
            if ($r -eq '0') { continue }
            if ($r -eq '1') { $runArgs=@('-Restore') }
            if ($r -eq '2') {
                $p=Read-FilePath 'Ruta absoluta al respaldo local; Enter = volver'
                if ($p) { $runArgs=@('-RestoreFrom',$p) }
            }
        }
    }
    # continue inside a switch is scoped to that switch in PowerShell.
    if ($selection -eq '9' -and $runArgs.Count -eq 0) { continue }
    if ($selection -in @('13','14','16') -and $runArgs.Count -eq 0) { [void](Read-Host 'Enter para volver al menu'); continue }
    if ($selection -in @('1','2','3','4','5','6','7','10','13','14','16','18') -and $runArgs -notcontains '-Preview') {
        if (Yes 'Reiniciar automaticamente si es necesario (guardar documentos, conectar cargador)' $true) { $runArgs += '-AutoRestart' }
    }
    Write-Host ''
    Write-Host ('Opciones: ' + $(if ($runArgs.Count) { $runArgs -join ' ' } else { '(predeterminadas)' })) -ForegroundColor Cyan
    if ($runArgs -contains '-Restore' -or $runArgs -contains '-RestoreFrom') {
        Write-Host 'Solo restaura ajustes registrados; no desinstala apps, parches ni recupera temporales.' -ForegroundColor Yellow
    } elseif ($runArgs -notcontains '-Preview') {
        Write-Host 'Ejecutar en la cuenta final. Office LTSC requiere licencia valida. Reanuda al entrar a la misma cuenta; no se fuerza cierre de programas.' -ForegroundColor Yellow
    }
    if (-not (Yes 'Ejecutar esta seleccion')) { continue }
    # PCs in use: the technician sees the marked list before anything is removed.
    if ($selection -in @('13','18') -and $runArgs -notcontains '-Preview') {
        $bloat=Join-Path $PSScriptRoot 'tecnofix-bloatware.ps1'
        if (Test-Path -LiteralPath $bloat) { & $exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $bloat -PauseAtEnd }
    }
    try {
        # Separate process: engine may elevate itself or call exit without closing this menu.
        & $exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $engine @runArgs
        $rc=$LASTEXITCODE
        Write-Host "`nCodigo de salida: $rc (0=OK, 1=error, 2=fallo lanzador, 3=avisos, 4=intervencion pendiente)."
        Write-Host 'Informes: C:\ProgramData\TECNOFIX-PostInstall\'
    } catch { Write-Host ('Error del lanzador: '+$_.Exception.Message) -ForegroundColor Red }
    Write-Host 'Si hay reinicio pendiente, iniciar sesion con la misma cuenta; se reanuda automaticamente. Opcion 10 manual; 11 cancela.'
    [void](Read-Host 'Enter para volver al menu')
}
