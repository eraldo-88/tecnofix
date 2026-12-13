# TECNOFIX - default programs for the installed applications.
# Windows protects choices already made by the user (UserChoice); those are never forced.
# Only types without a choice are assigned; the rest is reported and chosen by hand in Settings.
[CmdletBinding()]
param([string]$Apps,[switch]$OpenSettings,[switch]$PassThru,[switch]$PauseAtEnd)
$ErrorActionPreference='Stop'

$catalog=@(
    @{Id='Chrome';Wid='Google.Chrome';Name='Google Chrome';Exe='chrome.exe';Paths=@('Google\Chrome\Application\chrome.exe');Types=@('.htm','.html','http','https')}
    @{Id='SumatraPDF';Wid='SumatraPDF.SumatraPDF';Name='SumatraPDF';Exe='SumatraPDF.exe';Paths=@('SumatraPDF\SumatraPDF.exe');Types=@('.pdf','.epub','.mobi','.cbz','.cbr')}
    @{Id='VLC';Wid='VideoLAN.VLC';Name='VLC';Exe='vlc.exe';Paths=@('VideoLAN\VLC\vlc.exe');Types=@('.mp4','.mkv','.avi','.mov','.wmv','.flv','.mpg','.mp3','.flac','.wav')}
    @{Id='7zip';Wid='7zip.7zip';Name='7-Zip';Exe='7zFM.exe';Paths=@('7-Zip\7zFM.exe');Types=@('.7z','.rar','.zip','.tar','.gz')}
)
$wanted=@($Apps -split ',' | Where-Object { $_ })
function Find-AppExe($App) {
    foreach ($base in @($env:ProgramFiles,${env:ProgramFiles(x86)},$env:LOCALAPPDATA)) {
        if (-not $base) { continue }
        foreach ($p in $App.Paths) { $full=Join-Path $base $p; if (Test-Path -LiteralPath $full) { return $full } }
    }
    return ''
}
# ProgIds the application registered itself (Capabilities).
function Get-RegisteredApp([string]$Name) {
    foreach ($hive in 'HKLM:','HKCU:') {
        $list=Get-Item -LiteralPath "$hive\SOFTWARE\RegisteredApplications" -ErrorAction SilentlyContinue
        if (-not $list) { continue }
        foreach ($value in $list.GetValueNames()) {
            if ($value -notlike "$Name*") { continue }
            $cap="$hive\"+[string]$list.GetValue($value)
            $map=@{}
            foreach ($sub in 'FileAssociations','URLAssociations') {
                $key=Get-Item -LiteralPath "$cap\$sub" -ErrorAction SilentlyContinue
                if ($key) { foreach ($n in $key.GetValueNames()) { $map[$n]=[string]$key.GetValue($n) } }
            }
            return @{Value=$value;Hive=$hive;Map=$map}
        }
    }
    return $null
}
function Get-OpeningExe([string]$Type) {
    if (-not ('Tecnofix.Assoc' -as [type])) {
        Add-Type -Namespace Tecnofix -Name Assoc -MemberDefinition '[DllImport("shlwapi.dll", CharSet=CharSet.Unicode)] public static extern uint AssocQueryString(int flags, int str, string assoc, string extra, System.Text.StringBuilder outBuffer, ref uint length); [DllImport("shell32.dll")] public static extern void SHChangeNotify(int eventId, int flags, System.IntPtr item1, System.IntPtr item2);'
    }
    $buffer=New-Object Text.StringBuilder 1024; $length=[uint32]1024
    # 2 = ASSOCSTR_EXECUTABLE; protocols need ASSOCF_IS_PROTOCOL (0x1000).
    $flags=if ($Type.StartsWith('.')) {0} else {0x1000}
    if ([Tecnofix.Assoc]::AssocQueryString($flags,2,$Type,'open',$buffer,[ref]$length) -ne 0) { return '' }
    return $buffer.ToString()
}
function Test-UserChoice([string]$Type) {
    $path=if ($Type.StartsWith('.')) { "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$Type\UserChoice" } else { "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\$Type\UserChoice" }
    return (Test-Path -LiteralPath $path)
}
function Set-ClassValue([string]$Path,[string]$Value) {
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    Set-ItemProperty -LiteralPath $Path -Name '(default)' -Value $Value
}
$results=@()
foreach ($app in $catalog) {
    if ($wanted.Count -and $wanted -notcontains $app.Id -and $wanted -notcontains $app.Wid) { continue }
    $exe=Find-AppExe $app
    if (-not $exe) { continue }
    $registered=Get-RegisteredApp $app.Name
    foreach ($type in $app.Types) {
        $progId=if ($registered -and $registered.Map[$type]) { $registered.Map[$type] } else { '' }
        $isFile=$type.StartsWith('.')
        if ($isFile -and -not $progId) {
            # The application did not register this type: a minimal ProgId of our own.
            $progId=$app.Id+'File'+$type
            Set-ClassValue "HKCU:\Software\Classes\$progId\shell\open\command" ('"'+$exe+'" "%1"')
            Set-ClassValue "HKCU:\Software\Classes\$progId\DefaultIcon" ('"'+$exe+'",0')
        }
        $current=Get-OpeningExe $type
        if ([IO.Path]::GetFileName($current) -ne $app.Exe -and $isFile -and -not (Test-UserChoice $type)) {
            Set-ClassValue "HKCU:\Software\Classes\$type" $progId
            [Tecnofix.Assoc]::SHChangeNotify(0x08000000,0,[IntPtr]::Zero,[IntPtr]::Zero)
            $current=Get-OpeningExe $type
        }
        $ok=[IO.Path]::GetFileName($current) -eq $app.Exe
        $results+=[pscustomobject]@{App=$app.Name;Type=$type;Ok=[bool]$ok;Registered=$(if ($registered) {$registered.Value} else {''});Hive=$(if ($registered) {$registered.Hive} else {''})}
    }
}
if ($PassThru) { return [pscustomobject]@{Items=$results} }

if (-not $results.Count) { Write-Host 'No se encontro ninguno de los programas.' -ForegroundColor Yellow }
foreach ($group in ($results | Group-Object App)) {
    $pending=@($group.Group | Where-Object { -not $_.Ok } | ForEach-Object Type)
    if ($pending.Count) { Write-Host ("{0}: falta elegir a mano {1}" -f $group.Name,($pending -join ' ')) -ForegroundColor Yellow }
    else { Write-Host ("{0}: predeterminado en todos sus tipos" -f $group.Name) -ForegroundColor Green }
}
if ($OpenSettings) {
    $build=[int](Get-CimInstance Win32_OperatingSystem).BuildNumber
    $groups=@($results | Where-Object { -not $_.Ok } | Group-Object App)
    foreach ($group in $groups) {
        $first=$group.Group[0]
        Write-Host "`nSe abre Configuracion para $($group.Name): elegirlo para $(($group.Group | ForEach-Object Type) -join ' ')" -ForegroundColor Cyan
        if ($build -ge 22000 -and $first.Registered) {
            $parameter=if ($first.Hive -eq 'HKLM:') {'registeredAppMachine'} else {'registeredAppUser'}
            Start-Process "ms-settings:defaultapps?$parameter=$([uri]::EscapeDataString($first.Registered))"
        } else { Start-Process 'ms-settings:defaultapps' }
        if ($build -lt 22000) { Write-Host 'En Windows 10 alcanza con tocar arriba Navegador web, Reproductor de musica y Reproductor de video.' }
        [void](Read-Host 'Enter para continuar')
    }
}
if ($PauseAtEnd) { [void](Read-Host 'Enter para volver al menu') }
