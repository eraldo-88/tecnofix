# TECNOFIX - Start menu with the installed programs. Replaces what was pinned; the user can change it afterwards.
[CmdletBinding()]
param([switch]$ListOnly,[switch]$PassThru,[switch]$PauseAtEnd)
$ErrorActionPreference='Stop'
function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }
function Stop-Here([string]$State,[string]$Detail) {
    Say $Detail $(if ($State -eq 'OK') {'Green'} else {'Yellow'})
    if ($PauseAtEnd) { [void](Read-Host 'Enter para continuar') }
    if ($PassThru) { [pscustomobject]@{State=$State;Detail=$Detail} }
}

# The installed programs first, then the basic tools. Only what exists on this PC is pinned.
function Get-Pins {
    $apps=@(Get-StartApps)
    $wanted=@(
        @{Name='^Google Chrome$'},@{Name='^Word( 2024)?$'},@{Name='^Excel( 2024)?$'},@{Name='^PowerPoint( 2024)?$'},
        @{Name='^LibreOffice Writer$'},@{Name='^LibreOffice Calc$'},@{Name='^SumatraPDF$'},@{Name='^VLC media player$'},@{Name='^7-Zip File Manager$'},
        @{Id='^Microsoft\.Windows\.Explorer$';System=$true},@{Id='^windows\.immersivecontrolpanel_';System=$true},
        @{Id='^Microsoft\.WindowsCalculator_';System=$true},@{Id='^Microsoft\.Windows\.Photos_';System=$true})
    foreach ($w in $wanted) {
        $app=$apps | Where-Object { if ($w.Name) { $_.Name -match $w.Name } else { $_.AppID -match $w.Id } } | Select-Object -First 1
        if ($app) { [pscustomobject]@{Name=$app.Name;Id=$app.AppID;Packaged=($app.AppID -match '!');System=[bool]$w.System} }
    }
}
# Windows 10: tiles on the right side of Start, three per row.
function Get-TileXml($Pins) {
    $tiles=for ($i=0; $i -lt $Pins.Count; $i++) {
        $id=[Security.SecurityElement]::Escape($Pins[$i].Id)
        $place='Size="2x2" Column="{0}" Row="{1}"' -f (2*($i % 3)),(2*[Math]::Floor($i/3))
        if ($Pins[$i].Packaged) { "          <start:Tile $place AppUserModelID=`"$id`" />" }
        else { "          <start:DesktopApplicationTile $place DesktopApplicationID=`"$id`" />" }
    }
    @('<?xml version="1.0" encoding="utf-8"?>'
      '<LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" Version="1">'
      '  <LayoutOptions StartTileGroupCellWidth="6" />'
      '  <DefaultLayoutOverride>'
      '    <StartLayoutCollection>'
      '      <defaultlayout:StartLayout GroupCellWidth="6">'
      '        <start:Group Name="Programas">'
      $tiles
      '        </start:Group>'
      '      </defaultlayout:StartLayout>'
      '    </StartLayoutCollection>'
      '  </DefaultLayoutOverride>'
      '</LayoutModificationTemplate>') -join "`r`n"
}
# Windows 11: pinned apps. applyOnce leaves the user free to change them.
function Get-PinJson($Pins) {
    $list=@(foreach ($pin in $Pins) { if ($pin.Packaged) { @{packagedAppId=$pin.Id} } else { @{desktopAppId=$pin.Id} } })
    ConvertTo-Json -Depth 4 -Compress -InputObject @{applyOnce=$true;pinnedList=$list}
}
function Restart-Shell {
    # Only this session's shell; Windows starts it again by itself.
    $session=(Get-Process -Id $PID).SessionId
    Get-Process explorer,StartMenuExperienceHost -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session } | Stop-Process -Force
    Start-Sleep -Seconds 8
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session })) { Start-Process explorer.exe }
}
function Set-StartLayout {
    $pins=@(Get-Pins)
    if (-not @($pins | Where-Object { -not $_.System }).Count) { Stop-Here 'AVISO' 'No se encontraron programas instalados para anclar.'; return }
    $names=($pins | ForEach-Object Name) -join ', '
    if ($ListOnly) { Stop-Here 'OK' "Se anclaria: $names"; return }
    $version=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build=[int]$version.CurrentBuild
    $key='HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
    if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
    if ($build -ge 22000) {
        # Without applyOnce the pins would be forced again at every sign-in, so older builds are left alone.
        if ($build -lt 26100 -or ($build -eq 26100 -and [int]$version.UBR -lt 4770)) { Stop-Here 'AVISO' 'Este Windows 11 es anterior a 24H2 actualizado: anclar a mano o actualizar primero.'; return }
        New-ItemProperty -LiteralPath $key -Name 'ConfigureStartPins' -Value (Get-PinJson $pins) -PropertyType String -Force | Out-Null
        Restart-Shell
        $note=if ([string]$version.EditionID -like 'Core*') {' En Windows 11 Home Microsoft no lo garantiza: comprobar el menu Inicio.'} else {' Si no cambio, cerrar sesion y volver a entrar.'}
        Stop-Here $(if ([string]$version.EditionID -like 'Core*') {'AVISO'} else {'OK'}) "Inicio configurado con: $names.$note"
    } else {
        $folder=Join-Path $env:ProgramData 'TECNOFIX-Inicio'
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        $file=Join-Path $folder 'LayoutModification.xml'
        Set-Content -LiteralPath $file -Value (Get-TileXml $pins) -Encoding UTF8
        # The policy locks Start while it exists: apply it, then remove it so the tiles stay editable.
        try {
            New-ItemProperty -LiteralPath $key -Name 'StartLayoutFile' -Value $file -PropertyType ExpandString -Force | Out-Null
            New-ItemProperty -LiteralPath $key -Name 'LockedStartLayout' -Value 1 -PropertyType DWord -Force | Out-Null
            Restart-Shell
        } finally {
            Remove-ItemProperty -LiteralPath $key -Name 'LockedStartLayout' -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath $key -Name 'StartLayoutFile' -ErrorAction SilentlyContinue
        }
        Restart-Shell
        Stop-Here 'OK' "Mosaicos de Inicio: $names."
    }
}

if (-not $ListOnly) {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        try {
            $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd') -Verb RunAs -Wait -PassThru
            exit $p.ExitCode
        } catch { Say 'No se concedieron permisos de administrador.' Red; if ($PauseAtEnd) { [void](Read-Host 'Enter para volver') }; exit 1 }
    }
}
Set-StartLayout
