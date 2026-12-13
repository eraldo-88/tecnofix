# TECNOFIX - check list driven with the keyboard: arrows move, space marks, Enter accepts, Esc cancels.
# Items: objects with Text, Group, Checked (bool) and optionally Help.
function Test-KeyList {
    try { return (-not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and [Console]::WindowHeight -ge 12) } catch { return $false }
}
function Read-ListKey { [string][Console]::ReadKey($true).Key }
function Clear-KeyBuffer { try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch { } }
function Format-ListLine([string]$Text,[int]$Width) { if ($Text.Length -gt $Width) { $Text.Substring(0,$Width) } else { $Text } }
function Show-KeyScreen($Items,[string]$Title,[int]$Cursor) {
    # Defaults in case the window size cannot be read.
    $columns=80; $lines=25
    try { $columns=[Console]::WindowWidth; $lines=[Console]::WindowHeight } catch { }
    $width=[Math]::Max(40,$columns-1)
    # Screen rows: a header before each new group, then its items.
    $rows=@(); $group=$null; $cursorRow=0
    for ($i=0; $i -lt $Items.Count; $i++) {
        if ($Items[$i].Group -ne $group) { $group=$Items[$i].Group; if ($group) { $rows+=,@(-1,$group) } }
        if ($i -eq $Cursor) { $cursorRow=$rows.Count }
        $rows+=,@($i,'')
    }
    $help=@()
    $text=[string]$Items[$Cursor].Help
    while ($text.Length -gt 0 -and $help.Count -lt 4) {
        $cut=if ($text.Length -le $width-2) {$text.Length} else {$text.LastIndexOf(' ',$width-2)}
        if ($cut -le 0) { $cut=[Math]::Min($text.Length,$width-2) }
        $help+='  '+$text.Substring(0,$cut).Trim(); $text=$text.Substring($cut).Trim()
    }
    $height=[Math]::Max(5,$lines-7-$help.Count)
    $first=[Math]::Max(0,[Math]::Min($cursorRow-[int]($height/2),$rows.Count-$height))
    $last=[Math]::Min($rows.Count,$first+$height)-1
    Clear-Host
    Write-Host (Format-ListLine $Title $width) -ForegroundColor Cyan
    Write-Host (Format-ListLine 'Flechas: moverse | Espacio: marcar/desmarcar | Enter: aceptar | Esc: cancelar' $width) -ForegroundColor DarkGray
    Write-Host (Format-ListLine 'N: desmarcar todo | R: volver a la seleccion inicial' $width) -ForegroundColor DarkGray
    if ($first -gt 0) { Write-Host '  ... hay mas arriba' -ForegroundColor DarkGray } else { Write-Host '' }
    foreach ($row in $rows[$first..$last]) {
        if ($row[0] -lt 0) { Write-Host (Format-ListLine "$($row[1]):" $width) -ForegroundColor Yellow; continue }
        $item=$Items[$row[0]]
        $line=Format-ListLine ("{0} [{1}] {2}" -f $(if ($row[0] -eq $Cursor) {'>'} else {' '}),$(if ($item.Checked) {'X'} else {' '}),$item.Text) $width
        if ($row[0] -eq $Cursor) { Write-Host $line -ForegroundColor Black -BackgroundColor Gray }
        else { Write-Host $line -ForegroundColor $(if ($item.Checked) {'White'} else {'DarkGray'}) }
    }
    if ($last -lt $rows.Count-1) { Write-Host '  ... hay mas abajo' -ForegroundColor DarkGray } else { Write-Host '' }
    Write-Host "Marcados: $(@($Items | Where-Object Checked).Count) de $($Items.Count)" -ForegroundColor Cyan
    foreach ($line in $help) { Write-Host $line }
}
# Returns $true when accepted and $false when cancelled; the choice stays in each item's Checked.
function Show-Checklist($Items,[string]$Title) {
    $initial=@($Items | ForEach-Object { [bool]$_.Checked })
    if (-not (Test-KeyList)) {
        # Consoles without key input (ISE, redirected): choose by number.
        while ($true) {
            Write-Host "`n$Title" -ForegroundColor Cyan
            for ($i=0; $i -lt $Items.Count; $i++) { Write-Host ("  [{0}] {1,2}. {2}" -f $(if ($Items[$i].Checked) {'X'} else {' '}),($i+1),$Items[$i].Text) }
            $answer=Read-Host 'Numeros para marcar o desmarcar | Enter = aceptar | 0 = cancelar'
            if ($null -eq $answer) { return $false }
            $answer=$answer.Trim()
            if ($answer -eq '0') { return $false }
            if (-not $answer) { return $true }
            foreach ($n in ($answer -split '[,; ]+' | Where-Object { $_ -match '^\d+$' })) { if ([int]$n -ge 1 -and [int]$n -le $Items.Count) { $Items[[int]$n-1].Checked=-not $Items[[int]$n-1].Checked } }
        }
    }
    $cursor=0
    # An Enter still waiting from the previous question must not accept the list.
    Clear-KeyBuffer
    while ($true) {
        Show-KeyScreen $Items $Title $cursor
        switch (Read-ListKey) {
            'UpArrow'   { $cursor=($cursor+$Items.Count-1) % $Items.Count }
            'DownArrow' { $cursor=($cursor+1) % $Items.Count }
            'PageUp'    { $cursor=[Math]::Max(0,$cursor-10) }
            'PageDown'  { $cursor=[Math]::Min($Items.Count-1,$cursor+10) }
            'Home'      { $cursor=0 }
            'End'       { $cursor=$Items.Count-1 }
            'Spacebar'  { $Items[$cursor].Checked=-not $Items[$cursor].Checked }
            'N'         { foreach ($item in $Items) { $item.Checked=$false } }
            'R'         { for ($i=0; $i -lt $Items.Count; $i++) { $Items[$i].Checked=$initial[$i] } }
            'Enter'     { Clear-Host; return $true }
            'Escape'    { Clear-Host; return $false }
        }
    }
}
# Single choice menu. Items: Id, Text, Help. Returns the Id, or '' for Esc.
function Show-Menu($Items,[string]$Title,[int]$Start=0) {
    if (-not (Test-KeyList)) {
        Write-Host "`n$Title" -ForegroundColor Cyan
        for ($i=0; $i -lt $Items.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i+1),$Items[$i].Text) }
        while ($true) {
            $answer=Read-Host 'Numero (0 = volver)'
            if ($null -eq $answer) { return '' }
            $answer=$answer.Trim()
            if ($answer -eq '0') { return '' }
            if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $Items.Count) { return $Items[[int]$answer-1].Id }
        }
    }
    $cursor=[Math]::Max(0,[Math]::Min($Start,$Items.Count-1))
    Clear-KeyBuffer
    while ($true) {
        $columns=80
        try { $columns=[Console]::WindowWidth } catch { }
        $width=[Math]::Max(40,$columns-1)
        $rule='=' * [Math]::Min($width,64)
        Clear-Host
        Write-Host $rule -ForegroundColor Cyan
        Write-Host (Format-ListLine "  $Title" $width) -ForegroundColor Cyan
        Write-Host $rule -ForegroundColor Cyan
        for ($i=0; $i -lt $Items.Count; $i++) {
            $line=Format-ListLine ("{0} {1}. {2}" -f $(if ($i -eq $cursor) {'>'} else {' '}),($i+1),$Items[$i].Text) $width
            if ($i -eq $cursor) { Write-Host $line -ForegroundColor Black -BackgroundColor Gray } else { Write-Host $line }
        }
        Write-Host ''
        $text=[string]$Items[$cursor].Help
        while ($text.Length -gt 0) {
            $cut=if ($text.Length -le $width-2) {$text.Length} else {$text.LastIndexOf(' ',$width-2)}
            if ($cut -le 0) { $cut=[Math]::Min($text.Length,$width-2) }
            Write-Host ('  '+$text.Substring(0,$cut).Trim()) -ForegroundColor Gray; $text=$text.Substring($cut).Trim()
        }
        Write-Host "`nFlechas: moverse | Enter o numero: elegir | Esc: volver" -ForegroundColor DarkGray
        $key=Read-ListKey
        if ($key -eq 'UpArrow') { $cursor=($cursor+$Items.Count-1) % $Items.Count }
        elseif ($key -eq 'DownArrow') { $cursor=($cursor+1) % $Items.Count }
        elseif ($key -eq 'Home') { $cursor=0 }
        elseif ($key -eq 'End') { $cursor=$Items.Count-1 }
        elseif ($key -eq 'Enter') { Clear-Host; return $Items[$cursor].Id }
        elseif ($key -eq 'Escape') { Clear-Host; return '' }
        elseif ($key -match '^(D|NumPad)([1-9])$' -and [int]$Matches[2] -le $Items.Count) { Clear-Host; return $Items[[int]$Matches[2]-1].Id }
    }
}
