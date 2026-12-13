# TECNOFIX - activation status and installation of the owner's product keys. Official Microsoft tools only.
[CmdletBinding()]
param([switch]$PauseAtEnd)
$ErrorActionPreference='Stop'
function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }
function Invoke-Vbs([string]$Script,[string[]]$Arguments) {
    & (Join-Path $env:SystemRoot 'System32\cscript.exe') //nologo $Script @Arguments | Out-Host
}
function Read-Key {
    $k=(Read-Host 'Clave (XXXXX-XXXXX-XXXXX-XXXXX-XXXXX), Enter para cancelar').Trim().ToUpperInvariant()
    if (-not $k) { return '' }
    if ($k -notmatch '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$') { Say 'Formato de clave no valido.' Red; return '' }
    return $k
}
function Show-Status {
    Say "`n--- Licencias instaladas ---" Cyan
    $list=@(Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL')
    foreach ($p in $list) {
        $state=if ($p.LicenseStatus -eq 1) {'ACTIVADO'} else {"SIN ACTIVAR (estado $($p.LicenseStatus))"}
        Say "$($p.Name): $state (clave ...$($p.PartialProductKey))"
    }
    if (-not $list.Count) { Say 'No hay claves instaladas.' Yellow }
    if (Get-OemKey) { Say 'El equipo trae una clave de Windows en el BIOS (opcion 3).' Green } else { Say 'El BIOS no informa ninguna clave de Windows.' }
}
function Get-OemKey { [string](Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey }
function Set-WindowsKey([string]$Key) {
    $slmgr=Join-Path $env:SystemRoot 'System32\slmgr.vbs'
    Invoke-Vbs $slmgr @('/ipk',$Key)
    $last=$Key.Substring($Key.Length-5)
    if (-not @(Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey='$last'").Count) { Say 'Windows no acepto la clave; no se intenta activar.' Red; return }
    Invoke-Vbs $slmgr @('/ato')
}
function Set-OfficeKey {
    $ospp=@($env:ProgramFiles,${env:ProgramFiles(x86)} | Where-Object { $_ } | ForEach-Object { Join-Path $_ 'Microsoft Office\Office16\ospp.vbs'; Join-Path $_ 'Microsoft Office\root\Office16\ospp.vbs' } | Where-Object { Test-Path -LiteralPath $_ }) | Select-Object -First 1
    if (-not $ospp) { Say 'No se encontro Office instalado (ospp.vbs).' Yellow; return }
    $key=Read-Key
    if (-not $key) { Invoke-Vbs $ospp @('/dstatus'); return }
    & (Join-Path $env:SystemRoot 'System32\cscript.exe') //nologo $ospp "/inpkey:$key" | Tee-Object -Variable lines | Out-Host
    # ospp.vbs ends with exit code 0 even when it rejects the key.
    if ($LASTEXITCODE -ne 0 -or ($lines -join ' ') -notmatch '(?i)successful|correctamente') { Say 'Office no acepto la clave; no se intenta activar.' Red; return }
    Invoke-Vbs $ospp @('/act')
}

$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd') -Verb RunAs -Wait -PassThru
        exit $p.ExitCode
    } catch { Say "No se pudo elevar: $($_.Exception.Message)" Red; exit 2 }
}
# No transcript: product keys must not end up in a log.
try {
    while ($true) {
        Say "`n=== TECNOFIX - Licencias ===" Cyan
        Say '  1. Ver estado de activacion'
        Say '  2. Ingresar una clave de Windows'
        Say '  3. Usar la clave de Windows del BIOS'
        Say '  4. Office: ingresar clave (Enter sin clave = ver estado)'
        Say '  0. Volver'
        $choice=Read-Host 'Selecciona una opcion'
        if ($choice -eq '0') { break }
        try {
            switch ($choice) {
                '1' { Show-Status }
                '2' { $k=Read-Key; if ($k) { Set-WindowsKey $k } }
                '3' { $k=Get-OemKey; if ($k) { Set-WindowsKey $k } else { Say 'El BIOS no informa ninguna clave.' Yellow } }
                '4' { Set-OfficeKey }
            }
        } catch { Say "ERROR: $($_.Exception.Message)" Red }
    }
} catch {
    Say "ERROR: $($_.Exception.Message)" Red
    if ($PauseAtEnd) { [void](Read-Host 'Enter para cerrar esta ventana') }
    exit 1
}
