#requires -Version 5.1
# TECNOFIX 1.8 - interactive console launcher. No system changes in this menu.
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
        if (Yes 'Usar un instalador ODT local en lugar de descargarlo') {
            $p=Read-FilePath 'Ruta completa al ODT oficial (.exe); Enter = descarga automatica'
            if ($p) { $a += @('-OdtPath',$p) }
        }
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
if (-not (Test-Path -LiteralPath $engine -PathType Leaf)) { throw 'No se encontro tecnofix.ps1. Extraer todo el ZIP.' }
. (Join-Path $PSScriptRoot 'tecnofix-lista.ps1')
function Item($Id,$Text,$Help) { [pscustomobject]@{Id=$Id;Text=$Text;Help=$Help} }
function Step-Item($Id,$Text,$Checked,$Help,$Group='Acciones') { [pscustomobject]@{Id=$Id;Text=$Text;Checked=$Checked;Help=$Help;Group=$Group} }
function Wait-Key { [void](Read-Host "`nEnter para volver al menu") }
function Restore-Console { if ($null -ne $consoleMode) { $null=[Tecnofix.Term]::SetConsoleMode($consoleIn,$consoleMode) } }
function Invoke-Tool([string]$File,[string[]]$Extra=@('-PauseAtEnd')) {
    $tool=Join-Path $PSScriptRoot $File
    if (-not (Test-Path -LiteralPath $tool)) { Write-Host "Falta ${File}: copiar la carpeta completa." -ForegroundColor Red; Wait-Key; return }
    & $exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $tool @Extra
}
# Do not capture the output of Invoke-Tool or Invoke-Engine: the child process needs the real console.
# The cleanup removes this program, so the menu must close afterwards.
function Invoke-Cleanup { Invoke-Tool 'tecnofix-borrar.ps1'; if ($LASTEXITCODE -eq 10) { Restore-Console; exit 0 } }
function Invoke-Engine([string[]]$Arguments) {
    try {
        # Separate process: the engine may elevate itself or call exit without closing this menu.
        & $exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $engine @Arguments | Out-Host
        $rc=[int]$LASTEXITCODE
        $meaning=@{0='Terminado sin problemas.';1='Termino con errores.';2='No se pudo iniciar.';3='Terminado con avisos.';4='Falta terminar: reiniciar e iniciar sesion con la misma cuenta.'}[$rc]
        Write-Host "`n$meaning (codigo $rc)" -ForegroundColor $(if ($rc -eq 0) {'Green'} else {'Yellow'})
        if ($Arguments -notcontains '-Preview') { Write-Host 'Resumen en el Escritorio (TECNOFIX-resumen.txt).' }
        $script:EngineCode=$rc
    } catch { Write-Host ('Error del lanzador: '+$_.Exception.Message) -ForegroundColor Red; $script:EngineCode=2 }
}
# One engine run for all the chosen steps, so it resumes after reboots and leaves a single report.
function Get-EngineArgs([hashtable]$Do) {
    $a=@()
    if ($Do.apps) { if ($Do.appList) { $a+=@('-AppList',$Do.appList) } } else { $a+='-SkipApps' }
    if ($Do.officeArgs) { $a+=$Do.officeArgs } elseif ($Do.office) { $a+=@('-Office','ProPlus','-OfficeBits',$(if ($Do.office32) {'32'} else {'64'})) } else { $a+=@('-Office','None') }
    if ($Do.bloat) { $a+='-RemoveBloat' }
    if (-not $Do.defaults) { $a+='-SkipDefaults' }
    if (-not $Do.updates) { $a+='-SkipUpdates' } elseif (-not $Do.drivers) { $a+='-SkipDrivers' }
    if (-not $Do.optimize) { $a+='-SkipOptimization' }
    if (-not $Do.cleanup) { $a+='-SkipCleanup' }
    if ($Do.simulate) { $a+='-Preview'; return $a }
    if ($Do.startmenu) { $a+='-StartLayout' }
    if ($Do.restart) { $a+='-AutoRestart' }
    return $a
}
function Test-LinkedOneDrive {
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    return [bool]((Test-OneDriveInstalled) -and (Test-OneDriveLinked))
}
# On a PC in use the Windows apps are removed only from the marked list, never by the optimisation.
function Get-InUseTweaks { @(& $engine -ListTweaks | Where-Object { $_.Rank -le 2 -and -not $_.Appx -and $_.Id -ne 'onedrive' } | ForEach-Object Id) }
function Restart-Question { Yes 'Reiniciar automaticamente si hace falta (guardar documentos, conectar el cargador)' $true }
function Start-Plan([string[]]$Lines) {
    Write-Host "`nSe va a ejecutar, en este orden:" -ForegroundColor Cyan
    for ($i=0; $i -lt $Lines.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i+1),$Lines[$i].Trim(' .')) }
    Write-Host ''
    Yes 'Empezar' $true
}
# Check list; returns the checked items, or nothing when cancelled.
function Select-Steps($Steps,[string]$Title) {
    if (-not (Show-Checklist $Steps $Title)) { return @() }
    @($Steps | Where-Object Checked)
}

function Run-NewPc {
    $steps=@(
        Step-Item 'bloat' 'Quitar programas preinstalados y Office de fabrica' $true 'McAfee, Norton, promociones, extras del fabricante, apps de Windows que sobran y la prueba de Microsoft 365. No pregunta uno por uno.' 'Instalar y preparar'
        Step-Item 'apps' 'Instalar Chrome, Sumatra PDF, VLC y 7-Zip' $true 'Ultima version con WinGet.' 'Instalar y preparar'
        Step-Item 'office' 'Instalar Microsoft Office LTSC 2024' $true 'ProPlus de 64 bits. Requiere una licencia por volumen valida.' 'Instalar y preparar'
        Step-Item 'office32' 'Office en 32 bits (equipos modestos)' $false 'Solo tiene efecto si Office esta marcado.' 'Instalar y preparar'
        Step-Item 'officeask' 'Elegir otra edicion o idioma de Office' $false 'Pregunta Standard, LibreOffice, idioma o instalador local.' 'Instalar y preparar'
        Step-Item 'defaults' 'Dejar esos programas como predeterminados' $true 'Windows protege algunos tipos: los que no se puedan asignar quedan avisados.' 'Instalar y preparar'
        Step-Item 'updates' 'Actualizar Windows' $true 'Actualizaciones estables, sin cambiar de version de Windows.' 'Actualizar'
        Step-Item 'drivers' 'Instalar controladores que ofrece Windows Update' $true 'Sin BIOS ni firmware. Solo si Actualizar Windows esta marcado.' 'Actualizar'
        Step-Item 'optimize' 'Optimizar (nivel intermedio)' $true 'Para elegirlas una por una: categoria Optimizacion.' 'Dejar a punto'
        Step-Item 'cleanup' 'Borrar temporales viejos' $true 'Temporales del usuario con mas de 48 horas.' 'Dejar a punto'
        Step-Item 'startmenu' 'Ordenar el menu Inicio con los programas instalados' $true 'Reemplaza lo anclado (tambien los accesos promocionales) por los programas instalados.' 'Dejar a punto'
        Step-Item 'restart' 'Reiniciar solo cuando haga falta' $true 'Guardar documentos y conectar el cargador. Al iniciar sesion continua.' 'Opciones'
        Step-Item 'simulate' 'Solo simular (no cambia nada)' $false 'Muestra que haria.' 'Opciones'
    )
    $chosen=@(Select-Steps $steps 'EQUIPO NUEVO - [X] = se hace')
    if (-not $chosen.Count) { return }
    $do=@{}; foreach ($s in $chosen) { $do[$s.Id]=$true }
    if (-not ($do.bloat -or $do.apps -or $do.office -or $do.updates -or $do.optimize -or $do.cleanup -or $do.startmenu)) { Write-Host 'No se eligio nada para ejecutar.' -ForegroundColor Yellow; Wait-Key; return }
    if ($do.office -and $do.officeask) { $do.officeArgs=@(Office-Options) }
    $lines=@($chosen | Where-Object { $_.Id -notin @('office32','officeask') -and ($_.Id -ne 'defaults' -or $do.apps) -and ($_.Id -ne 'drivers' -or $do.updates) } | ForEach-Object Text)
    if (-not (Start-Plan $lines)) { return }
    Invoke-Engine (Get-EngineArgs $do)
    Wait-Key
}
function Run-Maintenance {
    $steps=@(
        Step-Item 'uninstall' 'Quitar programas que sobran (se muestra la lista)' $true 'Aparece la lista marcada y se desmarca lo que el cliente quiera conservar.'
        Step-Item 'optimize' 'Optimizar (nivel intermedio)' $true 'No desinstala apps (eso se elige en la lista) ni toca OneDrive.'
        Step-Item 'optimizeask' 'Elegir las optimizaciones una por una' $false 'Abre la lista; solo tiene efecto si Optimizar esta marcado.'
        Step-Item 'onedrive' 'Desactivar OneDrive trayendo los archivos al equipo' $false 'Descarga lo que este en la nube, mueve Escritorio, Documentos, Imagenes y demas al equipo, y desvincula.'
        Step-Item 'cleanup' 'Borrar temporales viejos' $true 'Temporales del usuario con mas de 48 horas.'
        Step-Item 'updates' 'Actualizar Windows y controladores' $false 'Puede tardar bastante.'
        Step-Item 'apps' 'Instalar o actualizar Chrome, Sumatra PDF, VLC y 7-Zip' $false 'Instala los que falten y actualiza los demas.'
        Step-Item 'defaults' 'Dejar esos programas como predeterminados' $false 'Solo junto con el paso anterior.'
        Step-Item 'trace' 'Borrar rastros de TECNOFIX al terminar' $false 'Conserva los respaldos para restaurar.'
        Step-Item 'restart' 'Reiniciar solo cuando haga falta' $true 'Avisar al cliente que guarde sus documentos.' 'Opciones'
    )
    $chosen=@(Select-Steps $steps 'MANTENIMIENTO - [X] = se hace')
    if (-not $chosen.Count) { return }
    $do=@{drivers=$true}; foreach ($s in $chosen) { $do[$s.Id]=$true }
    $engineWork=$do.optimize -or $do.cleanup -or $do.updates -or $do.apps -or $do.onedrive
    if (-not ($engineWork -or $do.uninstall -or $do.trace)) { Write-Host 'No se eligio nada para ejecutar.' -ForegroundColor Yellow; Wait-Key; return }
    if (-not (Start-Plan @($chosen | Where-Object { ($_.Id -ne 'defaults' -or $do.apps) -and $_.Id -ne 'optimizeask' } | ForEach-Object Text))) { return }
    if ($do.uninstall) { Invoke-Tool 'tecnofix-bloatware.ps1' }
    $rc=0
    if ($engineWork) {
        $ids=@()
        if ($do.optimize) {
            $ids=@(Get-InUseTweaks)
            if ($do.optimizeask) {
                $list=@(& $engine -ListTweaks | Where-Object { -not $_.Appx -and $_.Id -ne 'onedrive' } | ForEach-Object { Step-Item $_.Id $_.Name ($ids -contains $_.Id) $_.Explain 'Optimizaciones' })
                $ids=@(Select-Steps $list 'OPTIMIZACIONES - [X] = se aplica' | ForEach-Object Id)
            }
        }
        if ($do.onedrive) { $ids+='onedrive' }
        $do.optimize=[bool]$ids.Count
        $a=@(Get-EngineArgs $do)
        if ($ids.Count) { $a+=@('-Tweaks',($ids -join ',')) }
        Invoke-Engine $a
        $rc=$script:EngineCode
    }
    if ($do.trace) {
        if ($rc -eq 4) { Write-Host 'Queda una ejecucion pendiente: los rastros se borran despues.' -ForegroundColor Yellow }
        else { Invoke-Cleanup }
    }
    Wait-Key
}
function Run-Tweaks([string[]]$Ids) {
    if ($Ids -contains 'onedrive' -and (Test-LinkedOneDrive) -and -not (Yes 'OneDrive tiene una cuenta vinculada. Traer sus archivos al equipo y desactivarlo')) { $Ids=@($Ids | Where-Object { $_ -ne 'onedrive' }) }
    if (-not $Ids.Count) { Write-Host 'No se eligio ninguna.' -ForegroundColor Yellow; Wait-Key; return }
    $a=@('-SkipApps','-Office','None','-SkipUpdates','-Tweaks',($Ids -join ','))
    if (-not @($Ids | Where-Object { $_ -ne 'temporales' }).Count) { $a+='-SkipOptimization' }
    if (Restart-Question) { $a+='-AutoRestart' }
    Invoke-Engine $a
    Wait-Key
}
function Run-TweakLevel([int]$Rank) {
    $chosen=@(& $engine -ListTweaks | Where-Object { $_.Rank -le $Rank })
    Write-Host 'Se va a aplicar:' -ForegroundColor Cyan
    foreach ($t in $chosen) { Write-Host " - $($t.Name): $($t.Explain)" }
    if (Yes 'Empezar' $true) { Run-Tweaks @($chosen | ForEach-Object Id) }
}
function Run-TweakList {
    # Starts with the recommended level marked.
    $groups=@{1='Conservadoras';2='Intermedias';3='Agresivas'}
    $list=@(& $engine -ListTweaks | ForEach-Object { Step-Item $_.Id $_.Name ($_.Rank -le 2) $_.Explain $groups[[int]$_.Rank] })
    $chosen=@(Select-Steps $list 'OPTIMIZACIONES - [X] = se aplica')
    if ($chosen.Count) { Run-Tweaks @($chosen | ForEach-Object Id) }
}
function Run-InstallApps {
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    $names=Get-InstalledNames
    $list=@(); $optional=@()
    foreach ($app in Get-TecnofixApps) {
        $found=[bool]@($names | Where-Object { $_ -match $app.Match }).Count
        if ($app.Appx) { $found=[bool](Get-AppxPackage -Name $app.Appx -ErrorAction SilentlyContinue) }
        $state=if ($found) {'Ya instalado: marcarlo lo actualiza.'} else {'No esta instalado.'}
        if ($app.Optional) { $optional+=Step-Item $app.Id $app.Name $false "$($app.About) $state" 'Opcionales' }
        else { $list+=Step-Item $app.Id $app.Name (-not $found) $state 'Programas' }
    }
    $list+=Step-Item 'libre' 'LibreOffice' $false 'Alternativa gratuita a Microsoft Office.' 'Programas'
    $list+=$optional
    $chosen=@(Select-Steps $list 'INSTALAR PROGRAMAS - [X] = se instala')
    if (-not $chosen.Count) { return }
    $ids=@($chosen | Where-Object { $_.Id -ne 'libre' } | ForEach-Object Id)
    $do=@{apps=[bool]$ids.Count;appList=($ids -join ',');defaults=$true}
    if (@($chosen | Where-Object { $_.Id -eq 'libre' }).Count) { $do.officeArgs=@('-Office','LibreOffice') }
    $do.restart=Restart-Question
    Invoke-Engine (Get-EngineArgs $do)
    Wait-Key
}
function Run-InstallOffice {
    $office=@(Office-Options)
    if ($office -contains 'None') { return }
    $do=@{officeArgs=$office;restart=(Restart-Question)}
    Invoke-Engine (Get-EngineArgs $do)
    Wait-Key
}
function Run-Updates { $a=@('-UpdatesOnly'); if (Restart-Question) { $a+='-AutoRestart' }; Invoke-Engine $a; Wait-Key }
function Run-OneDrive {
    Write-Host 'Descarga lo que este solo en la nube, desinstala OneDrive, mueve Escritorio, Documentos, Imagenes y demas al equipo y lo desvincula.' -ForegroundColor Cyan
    Write-Host 'Antes: cerrar los archivos abiertos y tener OneDrive sincronizado y con Internet.' -ForegroundColor Yellow
    if (-not (Yes 'Empezar')) { return }
    Invoke-Engine @('-SkipApps','-Office','None','-SkipUpdates','-SkipCleanup','-Tweaks','onedrive')
    Wait-Key
}
function Run-Temp { Invoke-Engine @('-SkipApps','-Office','None','-SkipUpdates','-SkipOptimization'); Wait-Key }
function Show-Plan {
    Write-Host 'Revisando el equipo (la busqueda de actualizaciones puede tardar)...' -ForegroundColor Cyan
    . (Join-Path $PSScriptRoot 'tecnofix-estado.ps1')
    $plan=@(Get-TecnofixPlan)
    foreach ($item in $plan) {
        $mark=if ($item.Key -eq 'Apps') {'OPCIONAL '} elseif ($item.Listo) {'LISTO    '} else {'PENDIENTE'}
        Write-Host ("  {0}  {1,-32} {2}" -f $mark,$item.Paso,$item.Detalle) -ForegroundColor $(if ($item.Key -eq 'Apps') {'Gray'} elseif ($item.Listo) {'Green'} else {'Yellow'})
    }
    return $plan
}
function Run-Pending {
    $plan=@(Show-Plan)
    $todo=@($plan | Where-Object { -not $_.Listo })
    if (-not $todo.Count) { Write-Host 'No queda nada pendiente.' -ForegroundColor Green; Wait-Key; return }
    if (-not (Yes 'Elegir que completar' $true)) { return }
    $keys=@($todo | ForEach-Object Key)
    $apps=@($todo | Where-Object { $_.Key -eq 'App' } | ForEach-Object Id)
    $od=$plan | Where-Object { $_.Key -eq 'OneDrive' }
    $list=@()
    if ($apps.Count) { $list+=Step-Item 'apps' "Instalar programas que faltan ($($apps.Count))" $true ($apps -join ', ') 'Pendiente' }
    if ($keys -contains 'Office') { $list+=Step-Item 'office' 'Instalar Office' $true 'Pregunta edicion e idioma.' 'Pendiente' }
    if ($keys -contains 'Updates') { $list+=Step-Item 'updates' 'Actualizar Windows' $true '' 'Pendiente' }
    if ($keys -contains 'Optimization') { $list+=Step-Item 'optimize' 'Aplicar optimizaciones' $true ([string]($plan | Where-Object { $_.Key -eq 'Optimization' }).Detalle) 'Pendiente' }
    if ($keys -contains 'OneDrive') { $list+=Step-Item 'onedrive' 'Quitar OneDrive' ($od.Detalle -notmatch 'vinculada') ([string]$od.Detalle) 'Pendiente' }
    if ($keys -contains 'Cleanup') { $list+=Step-Item 'cleanup' 'Borrar temporales viejos' $true '' 'Pendiente' }
    $list+=Step-Item 'uninstall' 'Revisar programas que sobran' $false 'Muestra la lista para quitar.' 'Ademas'
    $chosen=@(Select-Steps $list 'COMPLETAR LO PENDIENTE - [X] = se hace')
    if (-not $chosen.Count) { return }
    $do=@{drivers=$true;defaults=$true}; foreach ($s in $chosen) { $do[$s.Id]=$true }
    $do.appList=$apps -join ','
    if ($do.office) { $do.officeArgs=@(Office-Options) }
    if ($do.uninstall) { Invoke-Tool 'tecnofix-bloatware.ps1' }
    if ($do.apps -or $do.office -or $do.updates -or $do.optimize -or $do.onedrive -or $do.cleanup) {
        $onlyOneDrive=$do.onedrive -and -not $do.optimize
        if ($onlyOneDrive) { $do.optimize=$true }
        $do.restart=Restart-Question
        $a=@(Get-EngineArgs $do)
        if ($onlyOneDrive) { $a+=@('-Tweaks',$(if ($do.cleanup) {'onedrive,temporales'} else {'onedrive'})) }
        elseif ($do.optimize) {
            $ids=@(Get-InUseTweaks)
            if ($do.onedrive) { $ids+='onedrive' }
            $a+=@('-Tweaks',($ids -join ','))
        }
        Invoke-Engine $a
    }
    Wait-Key
}
function Run-Restore {
    $r=Show-Menu @(
        Item 'all' 'Restaurar todos los respaldos pendientes' 'Vuelve ajustes y servicios a como estaban. No reinstala programas quitados.'
        Item 'file' 'Elegir un archivo de respaldo' 'Ruta a un Cambios.clixml de este equipo.'
    ) 'RESTAURAR AJUSTES'
    if ($r -eq 'all') { if (Yes 'Restaurar ahora') { Invoke-Engine @('-Restore'); Wait-Key } }
    if ($r -eq 'file') {
        $p=Read-FilePath 'Ruta absoluta al respaldo local; Enter = volver'
        if ($p) { Invoke-Engine @('-RestoreFrom',$p); Wait-Key }
    }
}
function Run-StartMenu { if (Yes 'Reemplazar lo anclado en Inicio por los programas instalados') { Invoke-Tool 'tecnofix-inicio.ps1' } }
function Run-Defaults { Invoke-Tool 'tecnofix-predeterminados.ps1' @('-OpenSettings','-PauseAtEnd') }
function Run-Remove { Invoke-Tool 'tecnofix-bloatware.ps1' }

function Invoke-NewPcChoice([string]$Id) {
    switch ($Id) {
        'auto' { Run-NewPc } 'apps' { Run-InstallApps } 'office' { Run-InstallOffice } 'updates' { Run-Updates } 'pending' { Run-Pending }
        'start' { Run-StartMenu }
        'preview' { Invoke-Engine @('-Preview','-RemoveBloat'); Wait-Key }
    }
}
function Invoke-MaintenanceChoice([string]$Id) {
    switch ($Id) { 'auto' { Run-Maintenance } 'security' { Invoke-Tool 'tecnofix-mantenimiento.ps1' } 'onedrive' { Run-OneDrive } 'remove' { Run-Remove } 'updates' { Run-Updates } 'temp' { Run-Temp } 'pending' { Run-Pending } }
}
function Invoke-OptimizationChoice([string]$Id) {
    if ($Id -eq 'auto') { Run-TweakList } else { Run-TweakLevel ([int]$Id) }
}
function Invoke-ProgramsChoice([string]$Id) {
    switch ($Id) {
        'auto' {
            $steps=@(
                Step-Item 'uninstall' 'Quitar programas que sobran (se muestra la lista)' $true ''
                Step-Item 'apps' 'Instalar Chrome, Sumatra PDF, VLC y 7-Zip' $true ''
                Step-Item 'defaults' 'Dejarlos como predeterminados' $true ''
            )
            $chosen=@(Select-Steps $steps 'PROGRAMAS - [X] = se hace')
            if (-not $chosen.Count -or -not (Start-Plan @($chosen | ForEach-Object Text))) { return }
            $ids=@($chosen | ForEach-Object Id)
            if ($ids -contains 'uninstall') { Run-Remove }
            if ($ids -contains 'apps') { Invoke-Engine (Get-EngineArgs @{apps=$true;defaults=($ids -contains 'defaults')}); Wait-Key }
            elseif ($ids -contains 'defaults') { Run-Defaults }
        }
        'remove' { Run-Remove } 'apps' { Run-InstallApps } 'office' { Run-InstallOffice } 'defaults' { Run-Defaults } 'start' { Run-StartMenu }
    }
}
function Invoke-RepairChoice([string]$Id) {
    switch ($Id) {
        'auto' {
            $steps=@(
                Step-Item 'status' 'Ver estado del equipo' $true 'Solo lectura.'
                Step-Item 'wu' 'Diagnosticar Windows Update' $true 'Abre su propio menu.'
                Step-Item 'licence' 'Revisar licencias' $true 'Estado de Windows y Office.'
            )
            foreach ($s in @(Select-Steps $steps 'REVISION - [X] = se hace')) {
                switch ($s.Id) {
                    'status' { $null=Show-Plan; [void](Read-Host "`nEnter para seguir") }
                    'wu' { Invoke-Tool 'tecnofix-wu.ps1' @() }
                    'licence' { Invoke-Tool 'tecnofix-licencias.ps1' }
                }
            }
        }
        'status' { $null=Show-Plan; Wait-Key } 'wu' { Invoke-Tool 'tecnofix-wu.ps1' @() } 'licence' { Invoke-Tool 'tecnofix-licencias.ps1' } 'restore' { Run-Restore }
    }
}
function Invoke-CloseChoice([string]$Id) {
    switch ($Id) {
        'auto' {
            $steps=@(
                Step-Item 'status' 'Ver estado final del equipo' $true 'Solo lectura.'
                Step-Item 'trace' 'Borrar rastros de TECNOFIX' $true 'Conserva los respaldos para restaurar.'
            )
            $ids=@(Select-Steps $steps 'CIERRE - [X] = se hace' | ForEach-Object Id)
            if ($ids -contains 'status') { $null=Show-Plan; [void](Read-Host "`nEnter para seguir") }
            if ($ids -contains 'trace') { Invoke-Cleanup }
        }
        'resume' { $a=@('-Resume'); if (Restart-Question) { $a+='-AutoRestart' } else { $a+='-NoAutoRestart' }; Invoke-Engine $a; Wait-Key }
        'cancel' { if (Yes 'Cancelar la ejecucion pendiente') { Invoke-Engine @('-CancelResume'); Wait-Key } }
        'trace' { Invoke-Cleanup }
    }
}

# Categories: the automatic chain goes first, then the single actions.
$categories=[ordered]@{
    'new'=@{Title='Equipo nuevo (post-instalacion)';Help='Instalar, actualizar y dejar listo un equipo recien formateado o de fabrica.';Handler='Invoke-NewPcChoice';Items=@(
        Item 'auto' 'AUTOMATICO: preparar el equipo completo' 'Muestra los pasos ya marcados: desmarcar lo que no se quiera y Enter. Es el uso habitual.'
        Item 'apps' 'Instalar programas' 'Chrome, Sumatra PDF, VLC, 7-Zip, LibreOffice y opcionales: WhatsApp, Zoom, Firefox, Adobe Reader, RustDesk.'
        Item 'office' 'Instalar Office' 'Elegir edicion, arquitectura e idioma.'
        Item 'updates' 'Actualizar Windows y controladores' 'Solo actualizaciones.'
        Item 'pending' 'Completar lo que falta' 'Revisa el equipo y ofrece unicamente lo pendiente.'
        Item 'start' 'Ordenar el menu Inicio' 'Ancla los programas instalados en lugar de lo que trae Windows.'
        Item 'preview' 'Simular la preparacion completa' 'No cambia nada: muestra que haria y que programas quitaria.')}
    'maintenance'=@{Title='Mantenimiento de un equipo en uso';Help='Quitar lo que sobra, optimizar y limpiar, eligiendo que conservar.';Handler='Invoke-MaintenanceChoice';Items=@(
        Item 'auto' 'AUTOMATICO: mantenimiento completo' 'Quitar lo que sobra (con lista), optimizar, limpiar y lo demas que se marque.'
        Item 'security' 'Malware, diagnostico y recuperacion' 'Revisar, limpiar y reparar en automatico, antivirus sospechosos, analisis sin conexion, memoria, red y recuperacion.'
        Item 'remove' 'Quitar programas' 'Lista marcada: se desmarca lo que se conserva.'
        Item 'updates' 'Actualizar Windows y controladores' 'Solo actualizaciones.'
        Item 'temp' 'Borrar temporales viejos' 'Temporales del usuario con mas de 48 horas.'
        Item 'onedrive' 'Desactivar OneDrive y traer los archivos' 'Mueve todo a las carpetas del equipo, fuera de la sincronizacion, y desvincula la cuenta.'
        Item 'pending' 'Completar lo que falta' 'Revisa el equipo y ofrece unicamente lo pendiente.')}
    'optimization'=@{Title='Optimizacion';Help='Por niveles o una por una.';Handler='Invoke-OptimizationChoice';Items=@(
        Item 'auto' 'AUTOMATICO: elegir varias y aplicarlas juntas' 'Lista con explicacion de cada una. Arranca marcado el nivel intermedio.'
        Item '1' 'Nivel conservador' 'Solo lo mas importante para el dia a dia.'
        Item '2' 'Nivel intermedio (recomendado)' 'Lo necesario, resignando algunos efectos y funciones.'
        Item '3' 'Nivel total' 'Todas las optimizaciones. Algunas apps de la Store pueden dejar de avisar.')}
    'programs'=@{Title='Programas';Help='Instalar, quitar y predeterminados.';Handler='Invoke-ProgramsChoice';Items=@(
        Item 'auto' 'AUTOMATICO: quitar lo que sobra, instalar y asignar' 'Primero la lista para quitar, despues los programas habituales y sus predeterminados.'
        Item 'remove' 'Quitar programas' 'Lista marcada: se desmarca lo que se conserva.'
        Item 'apps' 'Instalar programas' 'Elegir cuales.'
        Item 'office' 'Instalar Office' 'Elegir edicion, arquitectura e idioma.'
        Item 'defaults' 'Programas predeterminados' 'Asigna lo que Windows permite y abre Configuracion para el resto.'
        Item 'start' 'Ordenar el menu Inicio' 'Ancla los programas instalados en lugar de lo que trae Windows.')}
    'repair'=@{Title='Reparacion y licencias';Help='Windows Update, estado del equipo, claves y restaurar ajustes.';Handler='Invoke-RepairChoice';Items=@(
        Item 'auto' 'AUTOMATICO: revision del equipo' 'Encadena estado, Windows Update y licencias, segun lo que se marque.'
        Item 'status' 'Ver estado del equipo' 'Solo lectura: que esta listo y que falta.'
        Item 'wu' 'Diagnosticar o reparar Windows Update' 'Tiene su propio menu; no repara nada sin confirmacion.'
        Item 'licence' 'Licencias de Windows y Office' 'Ver el estado o ingresar una clave propia.'
        Item 'restore' 'Restaurar ajustes respaldados' 'Deshace optimizaciones registradas.')}
    'close'=@{Title='Cierre y pendientes';Help='Reanudar, cancelar y borrar rastros.';Handler='Invoke-CloseChoice';Items=@(
        Item 'auto' 'AUTOMATICO: cerrar el trabajo' 'Muestra el estado final y borra los rastros, segun lo que se marque.'
        Item 'resume' 'Reanudar una ejecucion pendiente' 'Sigue donde quedo (normalmente lo hace sola al iniciar sesion).'
        Item 'cancel' 'Cancelar la ejecucion pendiente' 'Deja de reanudarse al iniciar sesion.'
        Item 'trace' 'Borrar rastros de TECNOFIX' 'Quita programa, informes y tarea. Conserva los respaldos.')}
}
$main=@($categories.Keys | ForEach-Object { Item $_ $categories[$_].Title $categories[$_].Help })
$main+=Item 'exit' 'Salir' 'Cierra el menu.'
$last=0
while ($true) {
    $id=Show-Menu $main 'TECNOFIX 1.8 | Windows 10/11' $last
    if (-not $id -or $id -eq 'exit') { Restore-Console; exit 0 }
    $last=[array]::IndexOf(@($main | ForEach-Object Id),$id)
    $category=$categories[$id]
    $position=0
    while ($true) {
        $choice=Show-Menu $category.Items $category.Title.ToUpper() $position
        if (-not $choice) { break }
        $position=[array]::IndexOf(@($category.Items | ForEach-Object Id),$choice)
        & $category.Handler $choice
    }
}
