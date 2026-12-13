# TECNOFIX - downloads the latest version to C:\TECNOFIX and opens the menu.
& {
    $ErrorActionPreference='Stop'
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $work=Join-Path $env:TEMP ('tecnofix-'+[guid]::NewGuid().ToString('N'))
    $dest=Join-Path $env:SystemDrive 'TECNOFIX'
    try {
        New-Item -ItemType Directory -Path $work | Out-Null
        $zip=Join-Path $work 'tecnofix.zip'
        Write-Host 'Descargando TECNOFIX...' -ForegroundColor Cyan
        $progress=$ProgressPreference; $ProgressPreference='SilentlyContinue'
        try { Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/eraldo-88/tecnofix/archive/refs/heads/main.zip' -OutFile $zip }
        finally { $ProgressPreference=$progress }
        Expand-Archive -LiteralPath $zip -DestinationPath $work
        $source=(Get-ChildItem -LiteralPath $work -Directory | Select-Object -First 1).FullName
        if (-not (Test-Path -LiteralPath (Join-Path $source 'tecnofix.ps1'))) { throw 'La descarga no contiene tecnofix.ps1.' }
        # C:\TECNOFIX runs elevated later: it is written by an elevated copy and only administrators may change it.
        $install=@'
$ErrorActionPreference='Stop'
try {
    $source='__SOURCE__'; $dest=Join-Path $env:SystemDrive 'TECNOFIX'
    if (Test-Path -LiteralPath $dest) {
        if ((Get-Item -LiteralPath $dest -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "$dest es un enlace a otra carpeta." }
    } else { New-Item -ItemType Directory -Path $dest | Out-Null }
    & "$env:SystemRoot\System32\icacls.exe" $dest /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo proteger $dest." }
    Get-ChildItem -LiteralPath $source -File | Where-Object { $_.Name -like 'tecnofix*' -or $_.Name -in @('LEEME.txt','Verificar-sintaxis.cmd') } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $dest -Force }
    exit 0
} catch { Write-Host $_.Exception.Message; Start-Sleep -Seconds 10; exit 1 }
'@
        $install=$install.Replace('__SOURCE__',$source.Replace("'","''"))
        $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($install))
        try { $copy=Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList "-NoProfile -EncodedCommand $encoded" -Verb RunAs -Wait -PassThru }
        catch { throw 'No se concedieron permisos de administrador.' }
        if ($copy.ExitCode -ne 0) { throw "No se pudo copiar TECNOFIX a $dest." }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
    & (Join-Path $dest 'tecnofix.cmd')
}
