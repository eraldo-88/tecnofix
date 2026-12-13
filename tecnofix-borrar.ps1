# TECNOFIX - removes its own files, reports and scheduled task from this PC. Restore backups are kept.
[CmdletBinding()]
param([switch]$PauseAtEnd)
$ErrorActionPreference='Stop'
function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }
function Stop-Here([int]$Code) { if ($PauseAtEnd) { [void](Read-Host 'Enter para continuar') }; exit $Code }
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd') -Verb RunAs -Wait -PassThru
        exit $p.ExitCode
    } catch { Say 'No se concedieron permisos de administrador.' Red; Stop-Here 1 }
}
$data=Join-Path $env:ProgramData 'TECNOFIX-PostInstall'
$state=Join-Path $data 'Activo.clixml'
if (Test-Path -LiteralPath $state) {
    $finished=$false
    try { $finished=[bool](Import-Clixml -LiteralPath $state).Finished } catch { }
    if (-not $finished) { Say 'Hay una intervencion sin terminar. Reanudarla o cancelarla (menu Cierre y pendientes) antes de borrar.' Yellow; Stop-Here 1 }
}
Say 'Se borran TECNOFIX, sus informes y la tarea programada de este equipo.' Yellow
Say 'Se conservan los respaldos: para restaurar, abrir TECNOFIX desde el pendrive: Reparacion y licencias > Restaurar.' Yellow
if ((Read-Host 'Continuar [S/N]').Trim().ToUpperInvariant() -ne 'S') { Stop-Here 0 }
Unregister-ScheduledTask -TaskName 'TECNOFIX-PostInstall-Resume' -Confirm:$false -ErrorAction SilentlyContinue
# The Start menu pins set by TECNOFIX stay; only the instruction that placed them is removed.
Remove-ItemProperty -LiteralPath 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'ConfigureStartPins' -ErrorAction SilentlyContinue
$failed=@()
# Keep the restore journals and the Windows Update repair backups; delete the rest.
foreach ($folder in @($data,(Join-Path $env:ProgramData 'TECNOFIX-WU'))) {
    if (-not (Test-Path -LiteralPath $folder)) { continue }
    try {
        if ((Get-Item -LiteralPath $folder -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'enlace inesperado' }
        $isData=($folder -eq $data)
        foreach ($file in @(Get-ChildItem -LiteralPath $folder -Recurse -Force -File)) {
            $backup=if ($isData) { $file.Name -like 'Cambios*.clixml' } else { $file.Extension -ne '.log' }
            if (-not $backup) { Remove-Item -LiteralPath $file.FullName -Force }
        }
        # Empty folders, deepest first.
        foreach ($dir in @(Get-ChildItem -LiteralPath $folder -Recurse -Force -Directory | Sort-Object { $_.FullName.Length } -Descending)) {
            if (-not @(Get-ChildItem -LiteralPath $dir.FullName -Force).Count) { Remove-Item -LiteralPath $dir.FullName -Force }
        }
        if (-not @(Get-ChildItem -LiteralPath $folder -Force).Count) { Remove-Item -LiteralPath $folder -Force }
    } catch { $failed+="$folder ($($_.Exception.Message))" }
}
# Program copies: only known files, only on the system disk; never the pendrive or the source folder.
$files=@('tecnofix.ps1','tecnofix-menu.ps1','tecnofix-estado.ps1','tecnofix-licencias.ps1','tecnofix-wu.ps1','tecnofix-predeterminados.ps1','tecnofix-bloatware.ps1','tecnofix-borrar.ps1','tecnofix-lista.ps1','tecnofix-inicio.ps1','tecnofix-onedrive.ps1','tecnofix-mantenimiento.ps1','tecnofix.sh','LEEME.txt','Verificar-sintaxis.cmd','tecnofix.cmd')
$folders=@($PSScriptRoot,(Join-Path $env:SystemDrive 'TECNOFIX')) | Sort-Object -Unique
$later=@()
foreach ($folder in $folders) {
    if (-not (Test-Path -LiteralPath (Join-Path $folder 'tecnofix.ps1'))) { continue }
    $drive=[IO.Path]::GetPathRoot($folder)
    if ($drive.TrimEnd('\') -ne $env:SystemDrive -or (New-Object IO.DriveInfo $drive).DriveType -ne 'Fixed') { Say "Se conserva (no esta en el disco del sistema): $folder"; continue }
    if (Test-Path -LiteralPath (Join-Path $folder 'NO-BORRAR.txt')) { Say "Se conserva (carpeta protegida): $folder"; continue }
    if (Test-Path -LiteralPath (Join-Path $folder '.git')) { Say "Se conserva (es la carpeta de trabajo del programa): $folder"; continue }
    foreach ($name in $files) {
        $path=Join-Path $folder $name
        # The launcher is still in use by this window; it is removed a few seconds after closing.
        if ($name -eq 'tecnofix.cmd' -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        try { Remove-Item -LiteralPath $path -Force } catch { $failed+=$path }
    }
    $later+=('del /f /q "{0}\tecnofix.cmd" >nul 2>&1 & rmdir "{0}" >nul 2>&1' -f $folder.TrimEnd('\'))
}
# The summary the engine leaves on the desktop.
foreach ($desktop in @([Environment]::GetFolderPath('DesktopDirectory'))+@(Get-ChildItem (Join-Path $env:SystemDrive 'Users') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'Desktop'; Join-Path $_.FullName 'OneDrive\Desktop'; Join-Path $_.FullName 'OneDrive\Escritorio' })) {
    if (-not $desktop) { continue }
    $summary=Join-Path $desktop 'TECNOFIX-resumen.txt'
    if ((Test-Path -LiteralPath $summary) -and [string](Get-Content -LiteralPath $summary -TotalCount 1 -ErrorAction SilentlyContinue) -like 'TECNOFIX *') { try { Remove-Item -LiteralPath $summary -Force } catch { $failed+=$summary } }
    $review=Join-Path $desktop 'TECNOFIX-revision.txt'
    if ((Test-Path -LiteralPath $review) -and [string](Get-Content -LiteralPath $review -TotalCount 1 -ErrorAction SilentlyContinue) -like 'TECNOFIX *') { try { Remove-Item -LiteralPath $review -Force } catch { $failed+=$review } }
    $battery=Join-Path $desktop 'TECNOFIX-bateria.html'
    if (Test-Path -LiteralPath $battery) { try { Remove-Item -LiteralPath $battery -Force } catch { $failed+=$battery } }
}
foreach ($folder in $folders) {
    if (-not (Test-Path -LiteralPath $folder) -or (Test-Path -LiteralPath (Join-Path $folder 'NO-BORRAR.txt'))) { continue }
    $others=@(Get-ChildItem -LiteralPath $folder -Force -ErrorAction SilentlyContinue | Where-Object { $files -notcontains $_.Name })
    if ($others.Count) { Say "Quedan archivos ajenos en ${folder}: $(($others | ForEach-Object Name) -join ', ')" Yellow }
}
if ($failed.Count) { Say "No se pudo borrar: $($failed -join '; ')" Red }
else { Say 'Listo: se quitaron informes, tarea y copias de TECNOFIX. Los respaldos quedan en C:\ProgramData.' Green }
if ($PauseAtEnd) { [void](Read-Host 'Enter para cerrar') }
if ($later.Count) {
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList ('/c ping -n 8 127.0.0.1 >nul & '+($later -join ' & ')) -WorkingDirectory $env:SystemRoot -WindowStyle Hidden
}
# 10 tells the menu to close.
exit 10
