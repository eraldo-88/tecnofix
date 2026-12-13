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
        if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest | Out-Null }
        Get-ChildItem -LiteralPath $source -File | Where-Object { $_.Name -like 'tecnofix*' -or $_.Name -in @('LEEME.txt','Verificar-sintaxis.cmd') } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $dest -Force }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
    & (Join-Path $dest 'tecnofix.cmd')
}
