@echo off
rem TS-WoW Updater - laedt die neueste Version von https://ts-auctionator.github.io
rem und ersetzt den Add-on-Ordner. Stellt das alte TS Auctionator automatisch auf TS-WoW um.
title TS-WoW Updater
powershell -NoProfile -ExecutionPolicy Bypass -Command "$c=[IO.File]::ReadAllText('%~f0'); $i=$c.IndexOf('#'+'POWERSHELL'); Invoke-Expression $c.Substring($i)"
echo.
pause
exit /b

#POWERSHELL
$ErrorActionPreference = 'Stop'
$url = 'https://github.com/TS-Auctionator/ts-auctionator.github.io/releases/latest/download/TSWoW.zip'
$ue = [char]0xFC; $ae = [char]0xE4; $oe = [char]0xF6
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

function Write-Step($t) { Write-Host "  $t" }
function Is-Forever($p) { $p -and (Test-Path -LiteralPath (Join-Path $p 'Interface\AddOns')) }
function Version-Of($folder, $tocName) {
  $toc = Join-Path $folder $tocName
  if (-not (Test-Path -LiteralPath $toc)) { return $null }
  $m = Select-String -LiteralPath $toc -Pattern '^## Version:\s*(.+)$' | Select-Object -First 1
  if ($m) { return $m.Matches[0].Groups[1].Value.Trim() } else { return $null }
}

# Gespeicherte Daten des alten TS Auctionator (WTF\Account\*\SavedVariables\TSAuctionator.lua)
# einmalig nach TSWoW.lua uebernehmen, damit Preise und Einstellungen bleiben.
function Migrate-Data($wow) {
  $wtf = Join-Path $wow 'WTF\Account'
  if (-not (Test-Path -LiteralPath $wtf)) { return 0 }
  $n = 0
  foreach ($acc in Get-ChildItem -LiteralPath $wtf -Directory) {
    $sv = Join-Path $acc.FullName 'SavedVariables'
    $oldF = Join-Path $sv 'TSAuctionator.lua'
    $newF = Join-Path $sv 'TSWoW.lua'
    if (-not (Test-Path -LiteralPath $oldF) -or (Test-Path -LiteralPath $newF)) { continue }
    $text = [IO.File]::ReadAllText($oldF)
    $out = $null
    if ($text -match '(?m)^TSWoWDB = ') {
      $out = $text   # schon neues Format (Uebergangsversion)
    } else {
      $i = $text.IndexOf('TSAuctionatorDB = ')
      if ($i -ge 0) {
        $body = $text.Substring($i + 'TSAuctionatorDB = '.Length).TrimEnd()
        $out = "`r`nTSWoWDB = {`r`n[`"auktionator`"] = " + $body + ",`r`n}`r`n"
      }
    }
    if ($out) {
      Copy-Item -LiteralPath $oldF -Destination ($oldF + '.vor-TSWoW.bak') -Force
      [IO.File]::WriteAllText($newF, $out, (New-Object System.Text.UTF8Encoding($false)))
      $n++
    }
  }
  return $n
}

Write-Host ''
Write-Host '  TS-WoW Updater' -ForegroundColor Yellow
Write-Host '  ==============' -ForegroundColor Yellow
Write-Host ''

try {
  # 1. WoW-Forever-Ordner finden (wird gemerkt)
  $cfgDir = Join-Path $env:APPDATA 'TS-Auctionator'
  $cfg = Join-Path $cfgDir 'wow-ordner.txt'
  $wow = $null
  if (Test-Path -LiteralPath $cfg) {
    $saved = (Get-Content -LiteralPath $cfg -Raw).Trim()
    if (Is-Forever $saved) { $wow = $saved }
  }
  if (-not $wow) {
    $cands = New-Object System.Collections.ArrayList
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft', 'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft') {
      try {
        $ip = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).InstallPath
        if ($ip) {
          $ip = $ip.TrimEnd('\')
          [void]$cands.Add((Join-Path $ip '_forever_'))
          [void]$cands.Add((Join-Path (Split-Path $ip -Parent) '_forever_'))
        }
      } catch {}
    }
    foreach ($d in (Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Root })) {
      foreach ($sub in 'World of Warcraft', 'Spiele\World of Warcraft', 'Games\World of Warcraft', 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft', 'Blizzard\World of Warcraft') {
        [void]$cands.Add((Join-Path (Join-Path $d $sub) '_forever_'))
      }
    }
    foreach ($c in $cands) { if (Is-Forever $c) { $wow = $c; break } }
  }
  if (-not $wow) {
    Write-Step "WoW-Ordner nicht gefunden. Bitte im Fenster den Ordner _forever_ ausw${ae}hlen."
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Ordner _forever_ in deinem World-of-Warcraft-Ordner ausw${ae}hlen"
    if ($dlg.ShowDialog() -ne 'OK') { throw 'Abgebrochen.' }
    $pick = $dlg.SelectedPath
    if (-not (Is-Forever $pick) -and (Is-Forever (Join-Path $pick '_forever_'))) { $pick = Join-Path $pick '_forever_' }
    if (-not (Is-Forever $pick)) {
      if (Test-Path -LiteralPath (Join-Path $pick 'Interface')) { New-Item -ItemType Directory -Force (Join-Path $pick 'Interface\AddOns') | Out-Null }
      else { throw "In diesem Ordner gibt es kein Interface\AddOns. Bitte den Ordner _forever_ w${ae}hlen." }
    }
    $wow = $pick
  }
  New-Item -ItemType Directory -Force $cfgDir | Out-Null
  Set-Content -LiteralPath $cfg -Value $wow -Encoding UTF8
  $target = Join-Path $wow 'Interface\AddOns\TSWoW'
  $oldAddon = Join-Path $wow 'Interface\AddOns\TSAuctionator'
  Write-Step "WoW-Ordner: $wow"

  # 2. Neueste Version laden
  Write-Step 'Lade neueste Version ...'
  $tmp = Join-Path $env:TEMP ('TSWoW-Update-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force $tmp | Out-Null
  $zip = Join-Path $tmp 'TSWoW.zip'
  Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
  Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
  $src = Join-Path $tmp 'TSWoW'
  if (-not (Test-Path -LiteralPath (Join-Path $src 'TSWoW.toc'))) { throw 'Die heruntergeladene Datei ist unvollst' + $ae + 'ndig.' }

  $old = Version-Of $target 'TSWoW.toc'
  $new = Version-Of $src 'TSWoW.toc'
  $hasOld = Test-Path -LiteralPath $oldAddon
  if ($old -and $old -eq $new -and -not $hasOld) {
    Write-Host ''
    Write-Host "  Du hast schon die neueste Version ($new). Nichts zu tun." -ForegroundColor Green
  } else {
    # Umstieg vom alten TS Auctionator: WoW muss dafuer geschlossen sein,
    # sonst ueberschreibt das Spiel beim Beenden die uebernommenen Daten.
    if ($hasOld) {
      while (Get-Process -Name 'Wow*' -ErrorAction SilentlyContinue) {
        Write-Host ''
        Write-Host "  Bitte World of Warcraft zuerst ganz schlie${oe}en (Umstieg auf TS-WoW)." -ForegroundColor Yellow
        Write-Host "  Danach hier eine Taste dr${ue}cken ..."
        [void][Console]::ReadKey($true)
      }
      $moved = Migrate-Data $wow
      if ($moved -gt 0) { Write-Step "Deine Daten aus TS Auctionator wurden ${ue}bernommen ($moved Account)." }
    }
    # 3. Ersetzen (nur der Add-on-Ordner, Einstellungen liegen in WTF und bleiben)
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    Copy-Item -LiteralPath $src -Destination $target -Recurse
    if ($hasOld) {
      Remove-Item -LiteralPath $oldAddon -Recurse -Force
      Write-Step "Altes TS Auctionator entfernt - TS-WoW enth${ae}lt jetzt alles."
    }
    Write-Host ''
    if ($old) { Write-Host "  Fertig: Version $old -> $new" -ForegroundColor Green }
    else { Write-Host "  Fertig: TS-WoW $new installiert" -ForegroundColor Green }
    Write-Step "L${ae}uft WoW gerade, im Chat /reload eingeben. Sonst einfach WoW starten."
  }
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
} catch {
  Write-Host ''
  Write-Host ("  Fehler: " + $_.Exception.Message) -ForegroundColor Red
  Write-Step "Notfalls die ZIP von https://ts-auctionator.github.io laden und von Hand entpacken."
}
