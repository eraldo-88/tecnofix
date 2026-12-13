# TECNOFIX - preinstalled programs. -Auto removes the safe list without asking (new PCs); without it, a marked list is shown first.
[CmdletBinding()]
param([switch]$ListOnly,[switch]$Auto,[switch]$PassThru,[switch]$PauseAtEnd,[string]$UserSid)
$ErrorActionPreference='Stop'
function Say([string]$Text,[string]$Color='Gray') { Write-Host $Text -ForegroundColor $Color }

# Never offered: drivers, firmware and update assistants, hardware controls, runtimes and what TECNOFIX installs.
$keep='driver|controlador|chipset|firmware|\bbios\b|^intel|^amd |nvidia|realtek|synaptics|\belan\b|touchpad|hotkey|hot key|bluetooth|wireless|wi-?fi|audio|graphics|display|serial io|management engine|rapid storage|support assist|supportassist|vantage|system update|myasus|care center|update assistant|samsung update|visual c\+\+|redistributable|\.net\b|webview2|runtime|directx|microsoft edge|microsoft update|windows|^google chrome|^vlc|sumatrapdf|^7-zip|libreoffice|hp ?software ?framework|system ?event|programmable ?key|power ?manager|wolf|hp ?sure|hp ?client ?security|security ?update ?service|mydell|dell ?optimizer|command ?center|control ?center|pc ?manager|legion ?space|armoury|system ?control|nitro ?sense|predator ?sense|quick ?access|acer ?sense|recovery|msi ?center|dragon ?center|battery ?calibration|steelseries|samsung ?settings|quick ?search|service ?station|dynabook|driver ?installer|smart ?assistant|lg ?update|on ?screen ?display|glance|\bdts\b|^microsoft (office|365)|office (16|ltsc|professional)|microsoft (visual|sql)'
# Security trials: removing them turns Microsoft Defender back on.
$antivirus='mcafee|webadvisor|norton|avast|\bavg\b|trend micro|kaspersky|\beset\b|bitdefender|panda'
# Games, promotions and trial offers.
$promo='wildtangent|candy crush|bubble witch|king\.com|booking|expressvpn|dropbox.*(promo|offer)|giftbox|promotion|jumpstart|welcome|solitaire|app ?explorer|app ?deals|forge ?of ?empires'
# Preinstalled on new PCs, but possibly installed on purpose on a PC already in use.
$social='tiktok|facebook|instagram|disney|linkedin|spotify|netflix|prime ?video|amazon(?!.*(corretto|workspaces|\baws\b))'
# Removed without asking only for these brands: other antivirus are usually chosen by the user.
$autoAntivirus='mcafee|webadvisor|norton'
# Often bought or holding user data: listed, never removed on its own.
$personal='corel|\bnero\b|roxio|winzip|filmora|musicmaker|samsung ?notes|digital ?delivery|video ?editor|photo ?editor'
# Vendor multimedia and productivity extras.
$extras='cyberlink|powerdirector|photodirector|powerdvd|power media|media ?suite|photo ?director|hp ?documentation|hp ?connection|quick ?drop|hp ?privacy|my ?hp\b|smart ?connect|smart ?meeting|ai ?now|msi ?help ?desk|samsung ?studio|smart ?things|galaxy ?book ?experience|virtoo|pc ?manuals|pc ?mover|audio ?recorder'

# Store apps, by exact package name. Listed here even if the user installed them.
$windowsJunk=@('Microsoft.SkypeApp','Microsoft.Office.OneNote','MicrosoftTeams','MSTeams','Microsoft.OutlookForWindows','microsoft.windowscommunicationsapps','Microsoft.Todos','Microsoft.Copilot','Microsoft.549981C3F5F10','Microsoft.BingNews','Microsoft.BingWeather','Microsoft.BingSearch','Microsoft.Getstarted','Microsoft.GetHelp','Microsoft.MicrosoftSolitaireCollection','Microsoft.MicrosoftOfficeHub','Microsoft.MixedReality.Portal','Microsoft.Microsoft3DViewer','Microsoft.3DBuilder','Microsoft.Print3D','Microsoft.MSPaint','Microsoft.People','Microsoft.WindowsMaps','Microsoft.WindowsFeedbackHub','Microsoft.OneConnect','Microsoft.Wallet','Microsoft.YourPhone','Microsoft.ZuneVideo','Microsoft.XboxApp','Microsoft.GamingApp','Microsoft.Windows.DevHome','MicrosoftCorporationII.MicrosoftFamily','Clipchamp.Clipchamp','Microsoft.PowerAutomateDesktop')
# Useful to some people: listed unmarked.
$windowsOptional=@('Microsoft.ZuneMusic','Microsoft.XboxGamingOverlay','Microsoft.MicrosoftStickyNotes','Microsoft.WindowsSoundRecorder','Microsoft.WindowsAlarms')
# Parts of Windows and hardware panels: never listed.
$storeKeep='^(Microsoft\.(WindowsStore|StorePurchaseApp|DesktopAppInstaller|Winget\.|WindowsCalculator|Windows\.Photos|WindowsCamera|WindowsNotepad|Paint$|ScreenSketch|WindowsTerminal|SecHealthUI|MicrosoftEdge|XboxIdentityProvider|XboxSpeechToTextOverlay|Xbox\.TCUI|GamingServices|LanguageExperiencePack|OneDrive|Surface|WidgetsPlatformRuntime|StartExperiencesApp|ApplicationCompatibilityEnhancements|OfficePushNotificationUtility|Office\.ActionsServer|VCLibs|NET\.|UI\.Xaml|WindowsAppRuntime)|Microsoft\..*Extensions?$|MicrosoftWindows\.|MicrosoftCorporationII\.(QuickAssist|WinAppRuntime)|Windows\.)|realtek|fortemedia|dolby|nahimic|waves|maxxaudio|conexant|cirrus|nvidia|radeon|advancedmicrodevices|appup\.|intel|synaptics|elanmicro|thunderbolt|printer|scanner|quickpanel|acersense|lenovocompanion|lenovosettings|dellupdate|asuspcassistant'
# Makers' update, diagnostic and keyboard tools.
$storeTools='care ?center|command ?update|diagnostic|screen ?pad|lenovo ?utility|\bupdate\b'
# Preinstalled means provisioned for every account; what the user installed from the Store is not.
function Get-Provisioned {
    $map=@{}
    try { foreach ($p in @(Get-AppxProvisionedPackage -Online)) { $map[[string]$p.DisplayName]=$p } }
    catch { if (-not $ListOnly) { Say "No se pudo leer las apps preinstaladas: $($_.Exception.Message)" Yellow } }
    $map
}
function Get-StoreGroup([string]$Name,[bool]$Preinstalled) {
    if ($windowsJunk -contains $Name) { return 'Windows' }
    if ($windowsOptional -contains $Name) { return 'WindowsOpcional' }
    # A maker's package called ...forWindows is not a part of Windows.
    $tested=if ($Name -match '^(Microsoft|Windows)') { $Name } else { $Name -replace 'windows','' }
    $group=Get-Group $tested
    if ($group -eq 'Antivirus') { return $group }
    # Package names are written together ("AcerCareCenter"): also test them split into words.
    $words=$tested -creplace '(?<=[a-z])(?=[A-Z])',' '
    if ($Name -match $storeKeep -or $group -eq 'Proteger' -or $words -match $keep -or $words -match $storeTools) { return 'Proteger' }
    if ($group -ne 'Otro') { return $group }
    # Unknown apps are removed on their own only when they are Microsoft's; a maker's may be needed.
    if (-not $Preinstalled) { return 'Otro' }
    if ($Name -match '^(Microsoft\.|MicrosoftCorporationII\.|Clipchamp\.)') { return 'Preinstalada' }
    return 'Fabricante'
}
function Get-Group([string]$Name) {
    if ($Name -match $antivirus) { return 'Antivirus' }
    if ($Name -match $keep) { return 'Proteger' }
    if ($Name -match $personal) { return 'Usuario' }
    if ($Name -match $social) { return 'Social' }
    if ($Name -match $promo) { return 'Sobra' }
    if ($Name -match $extras) { return 'Extra' }
    return 'Otro'
}
function Get-Installed {
    $seen=@{}
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p=Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            $name=[string]$p.DisplayName
            if (-not $name -or $p.SystemComponent -eq 1 -or $p.ParentKeyName -or $seen[$name] -or $name -match '^(Update|Security Update|Hotfix) ') { continue }
            $seen[$name]=$true
            $group=if ([string]$p.UninstallString -match 'productstoremove=(O365HomePremRetail|OneNoteFreeRetail)\.') {'OfficeFabrica'} else {Get-Group "$name"}
            [pscustomobject]@{Name=$name;Publisher=[string]$p.Publisher;Group=$group;Kind='Programa';Id=$key.PSChildName;Msi=($p.WindowsInstaller -eq 1);Command=[string]$(if ($p.QuietUninstallString) {$p.QuietUninstallString} else {$p.UninstallString});PerUser=$root.StartsWith('HKCU');Key=$key.PSPath}
        }
    }
    $provisioned=Get-Provisioned
    $present=@{}
    foreach ($a in @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.NonRemovable -and -not $_.IsFramework -and [string]$_.SignatureKind -ne 'System' })) {
        $present[[string]$a.Name]=$true
        $group=Get-StoreGroup ([string]$a.Name) $provisioned.ContainsKey([string]$a.Name)
        if ($group -ne 'Proteger') { [pscustomobject]@{Name=$a.Name;Publisher='';Group=$group;Kind='Store';Id=$a.PackageFullName;Msi=$false;Command='';PerUser=$true;Key=''} }
    }
    # Waiting to be installed in new accounts.
    foreach ($name in @($provisioned.Keys | Where-Object { -not $present[$_] })) {
        $group=Get-StoreGroup $name $true
        if ($group -ne 'Proteger') { [pscustomobject]@{Name=$name;Publisher='';Group=$group;Kind='Provisioned';Id=$provisioned[$name].PackageName;Msi=$false;Command='';PerUser=$false;Key=''} }
    }
}
function Test-OneNoteData {
    $folder=Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.Office.OneNote_8wekyb3d8bbwe\LocalState\AppData\Local\OneNote'
    return [bool]@(Get-ChildItem -LiteralPath $folder -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1).Count
}
# A signed-in account usually means the subscription is being paid.
function Test-OfficeSignIn { @(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\Office\16.0\Common\Identity\Identities' -ErrorAction SilentlyContinue).Count -gt 0 }
# Splits an uninstall command and accepts only programs stored where standard users cannot write.
function Get-SafeCommand([string]$Command) {
    if ($Command -match '^\s*"([^"]+)"\s*(.*)$') { $exe=$Matches[1]; $rest=$Matches[2] }
    elseif ($Command -match '^\s*(.+?\.exe)\s*(.*)$') { $exe=$Matches[1]; $rest=$Matches[2] }
    else { return $null }
    $exe=[Environment]::ExpandEnvironmentVariables($exe)
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { return $null }
    $full=(Get-Item -LiteralPath $exe).FullName
    foreach ($base in @($env:ProgramFiles,${env:ProgramFiles(x86)},$env:SystemRoot)) {
        if ($base -and $full.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)) { return @{Exe=$full;Args=$rest} }
    }
    return $null
}
# Waits until the entry disappears. Some uninstallers hand over to another process and return at once.
function Wait-Removal([string]$Key,$Process) {
    $exited=0
    for ($second=0; $second -lt 300; $second+=2) {
        if (-not (Test-Path -LiteralPath $Key)) { return }
        if (-not $Process -or $Process.HasExited) { $exited+=2; if ($exited -ge 90) { return } }
        Start-Sleep -Seconds 2
    }
}
# Without this, Windows brings the app back for new accounts and with updates.
function Remove-Provisioning([string]$Name) {
    $package=(Get-Provisioned)[$Name]
    if ($package) {
        Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName -ErrorAction Stop | Out-Null
        $key="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Deprovisioned\$($Name)_$($package.PublisherId)"
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
    }
    if ($Name -eq 'Microsoft.OutlookForWindows') {
        # Microsoft Learn, "Control the installation and use of new Outlook".
        $oobe='HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe'
        if ([Environment]::OSVersion.Version.Build -lt 22000) {
            if (-not (Test-Path -LiteralPath $oobe)) { New-Item -Path $oobe -Force | Out-Null }
            New-ItemProperty -LiteralPath $oobe -Name 'BlockedOobeUpdaters' -Value '["MS_Outlook"]' -PropertyType String -Force | Out-Null
        } elseif (Test-Path -LiteralPath "$oobe\OutlookUpdate") { Remove-Item -LiteralPath "$oobe\OutlookUpdate" -Recurse -Force }
        else { Remove-ItemProperty -LiteralPath $oobe -Name 'OutlookUpdate' -ErrorAction SilentlyContinue }
    }
}
function Uninstall-Item($Item) {
    if ($Item.Kind -in @('Store','Provisioned')) {
        if ($Item.Kind -eq 'Store') { Remove-AppxPackage -Package $Item.Id -ErrorAction Stop }
        try { Remove-Provisioning $Item.Name } catch { return "quitado de este usuario; no se pudo bloquear su reinstalacion: $($_.Exception.Message)" }
        return 'quitado'
    }
    if ($Item.PerUser) { return 'instalado por usuario: quitarlo a mano desde Configuracion' }
    if ($Item.Msi -and $Item.Id -match '^\{[0-9A-Fa-f-]{36}\}$') {
        $p=Start-Process (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList "/x $($Item.Id) /qn /norestart" -Wait -PassThru
        if ($p.ExitCode -in @(3010,1641)) { return 'quitado (requiere reiniciar)' }
    } else {
        if (-not (Test-Path -LiteralPath $Item.Key)) { return 'quitado' }
        $command=Get-SafeCommand $Item.Command
        if (-not $command) { return 'no se pudo lanzar su desinstalador: quitarlo a mano desde Configuracion' }
        $arguments=[string]$command.Args
        if ($Item.Group -eq 'OfficeFabrica') {
            # Unattended only on a new PC. On a PC in use, open documents must not be closed.
            if (-not $Auto -and (Get-Process WINWORD,EXCEL,POWERPNT,OUTLOOK,ONENOTE -ErrorAction SilentlyContinue)) { return 'hay programas de Office abiertos: guardar, cerrarlos y volver a quitarlo' }
            $arguments+=' DisplayLevel=False'
            if ($Auto) { $arguments+=' forceappshutdown=True' }
        }
        elseif ([IO.Path]::GetFileName($command.Exe) -match '^unins\d{3}\.exe$' -and $arguments -notmatch 'SILENT') { $arguments+=' /VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
        $start=@{FilePath=$command.Exe;PassThru=$true}
        if ($arguments.Trim()) { $start.ArgumentList=$arguments.Trim() }
        if ($script:OpenWindow -and -not $script:OpenWindow.HasExited) { return 'hay otro desinstalador abierto: quitarlo despues con Programas > Quitar programas' }
        Say '  Si aparece una ventana del desinstalador, completarla; el proceso sigue solo.' Yellow
        $process=Start-Process @start
        Wait-Removal $Item.Key $process
        if ((Test-Path -LiteralPath $Item.Key) -and $process -and -not $process.HasExited) { $script:OpenWindow=$process }
    }
    if (Test-Path -LiteralPath $Item.Key) { return 'SIGUE INSTALADO' }
    return 'quitado'
}

if (-not $ListOnly) {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        try {
            $p=Start-Process -FilePath $exe -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -PauseAtEnd -UserSid '+$identity.User.Value) -Verb RunAs -Wait -PassThru
            exit $p.ExitCode
        } catch { Say 'No se concedieron permisos de administrador.' Red; if ($PauseAtEnd) { [void](Read-Host 'Enter para volver') }; exit 1 }
    }
}
# Elevated with another account, the list and the removals would be that account's.
if ($UserSid -and $UserSid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
    Say 'Se pidio permiso con otra cuenta: iniciar sesion con la cuenta del cliente (administradora) y repetir.' Red
    if ($PauseAtEnd) { [void](Read-Host 'Enter para volver') }
    exit 1
}
Say "`nRevisando programas preinstalados..." Cyan
$all=@(Get-Installed)
if ($ListOnly -and -not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Say 'Simulacion sin permisos de administrador: no se puede saber que apps vienen preinstaladas; la lista real puede incluir mas.' Yellow
}
if ($Auto) {
    $signedIn=Test-OfficeSignIn
    $report=@()
    $groups=@('Sobra','Extra','Social','OfficeFabrica','Windows','Preinstalada')
    # Uninstallers that may need a click go first, while the technician is still at the PC.
    $targets=@($all | Where-Object { $_.Group -in $groups -or ($_.Group -eq 'Antivirus' -and $_.Name -match $autoAntivirus) } | Sort-Object @{Expression={ if ($_.Group -eq 'Antivirus') {0} elseif ($_.Kind -eq 'Programa' -and -not $_.Msi) {1} else {2} }},Name)
    foreach ($item in $targets) {
        if ($item.Group -eq 'OfficeFabrica' -and $signedIn) { $state='se conserva: hay una cuenta iniciada en Office' }
        elseif ($ListOnly) { $state='se quitaria' }
        else {
            Say "Quitando $($item.Name)..." Cyan
            try { $state=Uninstall-Item $item } catch { $state="error: $($_.Exception.Message)" }
        }
        Say "  $($item.Name): $state" $(if ($state -like 'quitado*') {'Green'} else {'Yellow'})
        $report+=[pscustomobject]@{Name=$item.Name;State=$state}
    }
    if (-not $targets.Count) { Say 'No hay nada que quitar de forma automatica.' Green }
    $unknown=@($all | Where-Object Group -eq 'Fabricante')
    if ($unknown.Count) {
        $text="revisar en Programas > Quitar programas: $(($unknown | ForEach-Object Name) -join ', ')"
        Say "  Apps del fabricante sin clasificar: $text" Yellow
        $report+=[pscustomobject]@{Name="$($unknown.Count) apps del fabricante sin clasificar";State=$text}
    }
    if ($PassThru) { return $report }
    if ($PauseAtEnd) { [void](Read-Host 'Enter para continuar') }
    exit 0
}
$signedIn=Test-OfficeSignIn
$sections=@(
    @('OfficeFabrica','Office de fabrica'),
    @('Antivirus','Antivirus'),
    @('Windows','Apps de Windows que sobran'),
    @('Preinstalada','Otras apps preinstaladas'),
    @('Fabricante','Apps del fabricante sin clasificar (sin marcar)'),
    @('Sobra','Juegos y promociones'),
    @('Social','Redes y entretenimiento'),
    @('Extra','Extras del fabricante'),
    @('Usuario','Pueden ser compras o tener datos del usuario'),
    @('WindowsOpcional','Otras apps de Windows (sin marcar)'),
    @('Otro','Otros programas instalados (sin marcar)'))
$list=@()
foreach ($section in $sections) {
    foreach ($item in @($all | Where-Object Group -eq $section[0] | Sort-Object Name)) {
        # Marked only when it is certainly unused: what may be paid for or hold data needs a decision.
        $note=''
        if ($section[0] -eq 'OfficeFabrica' -and $signedIn) { $note='  (HAY UNA CUENTA INICIADA: puede estar pagado)' }
        elseif ($section[0] -eq 'Antivirus' -and $item.Name -notmatch $autoAntivirus) { $note='  (puede estar pago)' }
        elseif ($section[0] -eq 'Usuario') { $note='  (puede ser comprado o tener datos)' }
        elseif ($item.Name -match 'Office\.OneNote' -and (Test-OneNoteData)) { $note='  (FUE USADO: puede tener notas sin sincronizar)' }
        $list+=[pscustomobject]@{Text=("{0}  {1}{2}" -f $item.Name,$item.Publisher,$note);Group=$section[1];Checked=($section[0] -notin @('Otro','WindowsOpcional','Fabricante') -and -not $note);Help=$(if ("$($item.Name)" -match 'OneNote') {'OneNote: las notas locales que no esten sincronizadas se pierden.'} elseif ("$($item.Name)" -match 'OutlookForWindows|communicationsapps') {'Si el cliente usa este programa de correo, desmarcarlo.'} else {''});Item=$item}
    }
}
$protected=@($all | Where-Object Group -eq 'Proteger').Count
if (-not $list.Count) { Say 'No se encontraron programas para quitar.' Green }
elseif ($ListOnly) {
    foreach ($entry in $list) { Say ("  [{0}] {1}" -f $(if ($entry.Checked) {'X'} else {' '}),$entry.Text) }
}
else {
    . (Join-Path $PSScriptRoot 'tecnofix-lista.ps1')
    $accepted=Show-Checklist $list "QUITAR PROGRAMAS - [X] = se quita. No se listan $protected protegidos (controladores, actualizadores, Windows)."
    $chosen=@($list | Where-Object Checked | ForEach-Object Item)
    if (-not $accepted -or -not $chosen.Count) { Say 'No se quita nada.' }
    else {
        # Uninstallers that may need a click go first.
        $chosen=@($chosen | Sort-Object @{Expression={ if ($_.Group -eq 'Antivirus') {0} elseif ($_.Kind -eq 'Programa' -and -not $_.Msi) {1} else {2} }},Name)
        Say "`nSe van a quitar $($chosen.Count): $(($chosen | ForEach-Object Name) -join ', ')" Cyan
        foreach ($c in $chosen) {
            Say "`n$($c.Name)..." Cyan
            try { $state=Uninstall-Item $c } catch { $state="error: $($_.Exception.Message)" }
            Say "  $state" $(if ($state -like 'quitado*') {'Green'} else {'Yellow'})
            if ($c.Group -eq 'Antivirus' -and $state -notlike 'quitado*') { Say '  Si sigue instalado, usar la herramienta oficial de eliminacion de su fabricante (en McAfee: MCPR).' Yellow }
        }
        if (@($chosen | Where-Object Group -eq 'Antivirus').Count) { Say "`nReiniciar y comprobar en Seguridad de Windows que Microsoft Defender quede activo." Yellow }
    }
}
if ($PauseAtEnd) { [void](Read-Host 'Enter para continuar') }
