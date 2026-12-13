#!/usr/bin/env bash
# TECNOFIX - Git Bash / MSYS2 on Windows, or WSL with Windows interop.
set -euo pipefail
base="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if command -v cygpath >/dev/null 2>&1; then
    win_script="$(cygpath -w "$base/tecnofix.ps1")"
    export MSYS2_ARG_CONV_EXCL='*'
elif command -v wslpath >/dev/null 2>&1; then
    win_script="$(wslpath -w "$base/tecnofix.ps1")"
else
    printf '%s\n' 'Ejecutar desde Git Bash/MSYS2 en Windows, o WSL con interoperabilidad.' 'Sin Bash, usar tecnofix.cmd.' >&2
    exit 2
fi
if ! command -v powershell.exe >/dev/null 2>&1; then
    printf '%s\n' 'No se encontro Windows PowerShell. Usar tecnofix.cmd desde Windows.' >&2
    exit 2
fi
exec powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$win_script" "$@"
