@echo off
setlocal
pushd "%~dp0"
powershell.exe -NoLogo -NoProfile -Command "$failed=$false; foreach($f in @('tecnofix.ps1','tecnofix-menu.ps1','tecnofix-wu.ps1','tecnofix-estado.ps1','tecnofix-licencias.ps1','tecnofix-predeterminados.ps1','tecnofix-bloatware.ps1','tecnofix-borrar.ps1','tecnofix-lista.ps1','tecnofix-inicio.ps1','tecnofix-onedrive.ps1','tecnofix-mantenimiento.ps1')) { $t=$null; $e=$null; [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Get-Location) $f),[ref]$t,[ref]$e); if($e.Count){$e | Format-List; $failed=$true}else{Write-Host ($f+': sintaxis OK') -ForegroundColor Green} }; if($failed){exit 1}"
set "RC=%ERRORLEVEL%"
popd
pause
exit /b %RC%
