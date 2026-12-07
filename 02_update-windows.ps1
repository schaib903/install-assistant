#Requires -Version 5.1
# Program Update + PC-Check - Windows
#
# ENCODING: this file must stay UTF-8 *with BOM*. Windows PowerShell 5.1 reads
# BOM-less files as ANSI, which would garble the German umlauts in the
# user-facing -Check output and notifications.
#
# Updates only the catalog programs from 01_install-windows.ps1 (via winget
# upgrade), not every winget package installed on the machine.
# Can be run manually or register itself as a daily task in the Windows
# Task Scheduler (-Register), which then runs unattended via -Silent.
# -Register copies this file to a stable per-user location first (see
# $StabilesSkript below), so the scheduled task keeps working even if the
# cloned repo folder it was originally run from gets deleted or moved, and
# puts a "PC-Check" shortcut on the desktop (runs this script with -Check).
# -Check is the end-user view (German): program updates, Windows Update,
#   reboot, Windows version support, antivirus, firewall, BitLocker, disk
#   space - with a traffic-light summary and the option to update right away.
# -Silent (scheduled task): updates, writes status.json, runs the same health
#   checks and shows a Windows notification only if something is red.
# -Status shows whether the daily task is registered and its last/next run.
# -Unregister removes the task, the stable copy, status.json and the shortcut.

param(
    [switch]$Silent,
    [switch]$Register,
    [switch]$Unregister,
    [switch]$Status,
    [switch]$Check
)

$ProgressPreference    = "SilentlyContinue"
$ErrorActionPreference = "Continue"

$AufgabenName      = "install-assistant - Daily Program Update"
# Earlier versions registered a weekly task; -Register/-Unregister clean it up.
$AlteAufgabenNamen = @("install-assistant - Weekly Program Update")
# SECURITY: the scheduled task runs this copy with highest privileges, so it
# must live where only Administrators can write (Program Files). A copy under
# %LOCALAPPDATA% (used by earlier versions) could be modified by any process
# running as the user and would then be executed elevated (UAC bypass).
$StabileAblage     = Join-Path $env:ProgramFiles "install-assistant"
$StabilesSkript    = Join-Path $StabileAblage "02_update-windows.ps1"
$StatusDatei       = Join-Path $StabileAblage "status.json"
$AlteAblage        = Join-Path $env:LOCALAPPDATA "install-assistant"   # earlier versions, cleaned up
$PowerShellExe     = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$Verknuepfung      = Join-Path ([Environment]::GetFolderPath("Desktop")) "PC-Check.lnk"

# Windows 11 Home/Pro end-of-servicing dates per feature update (source:
# learn.microsoft.com/lifecycle/products/windows-11-home-and-pro). Add new
# versions here once Microsoft publishes them; unknown versions are shown as
# "not listed" instead of being guessed.
$SupportEnde = @{
    "21H2" = "2023-10-10"
    "22H2" = "2024-10-08"
    "23H2" = "2025-11-11"
    "24H2" = "2026-10-13"
    "25H2" = "2027-10-12"
}

# ─── Catalog (must be kept in sync with 01_install-windows.ps1) ───────────────
# Both Firefox builds are listed because 01_install-windows.ps1 installs the
# German one (Mozilla.Firefox.de) on a German Windows; the other is skipped.

$Programme = @(
    @{ Name = "Firefox (en-US)";      ID = "Mozilla.Firefox" }
    @{ Name = "Firefox (de)";         ID = "Mozilla.Firefox.de" }
    @{ Name = "Google Chrome";        ID = "Google.Chrome" }
    @{ Name = "Brave Browser";        ID = "Brave.Brave" }
    @{ Name = "Notepad++";            ID = "Notepad++.Notepad++" }
    @{ Name = "VLC";                  ID = "VideoLAN.VLC" }
    @{ Name = "7-Zip";                ID = "7zip.7zip" }
    @{ Name = "Adobe Acrobat Reader"; ID = "Adobe.Acrobat.Reader.64-bit" }
    @{ Name = "VS Code";              ID = "Microsoft.VisualStudioCode" }
    @{ Name = "Git";                  ID = "Git.Git" }
    @{ Name = "Python 3.10";          ID = "Python.Python.3.10" }
    @{ Name = "Python 3.11";          ID = "Python.Python.3.11" }
    @{ Name = "Python 3.12";          ID = "Python.Python.3.12" }
    @{ Name = "Python 3.13";          ID = "Python.Python.3.13" }
)

# ─── Helper functions ───────────────────────────────────────────────────────

function Abschnitt([string]$Titel) {
    Write-Host ""
    Write-Host "  >> $Titel" -ForegroundColor Yellow
    Write-Host ("  " + ("-" * 54)) -ForegroundColor DarkGray
}

$OkCodes              = @(0, -1978335189, -1978335106, 3010)
$NeustartCodes        = @(-1978335106, 3010)
$NichtInstalliertCode = -1978335212   # also returned by "winget list" when nothing matches

# All catalog IDs come from the "winget" community source. Pinning
# --source winget keeps winget from also querying the "msstore" source, which
# fails with 0x8A15005E (-1978335138, "server certificate did not match")
# when the HTTPS connection is inspected (antivirus web shield, proxy).
function Winget-Aktualisiere([string]$ID) {
    $ausgabe = winget upgrade --id $ID --exact --source winget --silent `
        --accept-package-agreements --accept-source-agreements 2>&1
    if (($OkCodes -notcontains $LASTEXITCODE) -and ($LASTEXITCODE -ne $NichtInstalliertCode)) {
        Write-Host "  winget output:" -ForegroundColor DarkGray
        $ausgabe | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
    }
    return $LASTEXITCODE
}

# One "winget upgrade" call lists every package with an update; the catalog
# entries are picked out of that table by their ID. NOT based on exit codes:
# "winget list --upgrade-available" returned 0 even when nothing was
# available, which made every installed program look outdated.
# Locale-independent: the row is split relative to the ID, not by the
# (translated) column headers. Row layout: Name  Id  Version  Available.
# Returns one object per catalog program with an update: Name, ID, Von, Nach.
function Hole-Katalog-Updates {
    $zeilen  = @(winget upgrade --source winget --accept-source-agreements 2>&1 | Out-String -Stream)
    $treffer = @()
    foreach ($p in $Programme) {
        $idRegex = "(?<![\w.+-])" + [regex]::Escape($p.ID) + "(?![\w.+-])\s+[<>]?\s*(\S+)\s+(\S+)"
        foreach ($zeile in $zeilen) {
            if ($zeile -match $idRegex) {
                $treffer += [pscustomobject]@{ Name = $p.Name; ID = $p.ID; Von = $Matches[1]; Nach = $Matches[2] }
                break
            }
        }
    }
    return $treffer
}

function Hole-Aufgabe {
    return Get-ScheduledTask -TaskName $AufgabenName -ErrorAction SilentlyContinue
}

function Erstelle-Verknuepfung {
    try {
        $wsh = New-Object -ComObject WScript.Shell
        $lnk = $wsh.CreateShortcut($Verknuepfung)
        $lnk.TargetPath       = $PowerShellExe
        $lnk.Arguments        = "-NoProfile -ExecutionPolicy Bypass -File `"$StabilesSkript`" -Check"
        $lnk.WorkingDirectory = $StabileAblage
        $lnk.Description      = "Prüft Updates, Virenschutz, Firewall, Verschlüsselung und Speicherplatz"
        $lnk.Save()
        return $true
    } catch {
        Write-Host "  [!!] Could not create the desktop shortcut: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Ist-Elevated {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Entferne-AlteAblage {
    foreach ($datei in @("02_update-windows.ps1", "status.json")) {
        $pfad = Join-Path $AlteAblage $datei
        if (Test-Path $pfad) { Remove-Item -Path $pfad -Force -ErrorAction SilentlyContinue }
    }
    if ((Test-Path $AlteAblage) -and -not (Get-ChildItem $AlteAblage -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -Path $AlteAblage -Force -ErrorAction SilentlyContinue
    }
}

function Registriere-Aufgabe {
    if (-not (Ist-Elevated)) {
        Write-Host "  [!!] Setting up the daily task needs Administrator rights." -ForegroundColor Red
        Write-Host "       Please start PowerShell as Administrator and run: .\02_update-windows.ps1 -Register" -ForegroundColor Yellow
        return $false
    }
    try {
        New-Item -ItemType Directory -Path $StabileAblage -Force -ErrorAction Stop | Out-Null
        if ($PSCommandPath -ne $StabilesSkript) {
            Copy-Item -Path $PSCommandPath -Destination $StabilesSkript -Force -ErrorAction Stop
        }
    } catch {
        Write-Host "  [!!] Could not copy the script to $StabileAblage`: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    $aktion    = New-ScheduledTaskAction -Execute $PowerShellExe `
        -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$StabilesSkript`" -Silent"
    $trigger   = New-ScheduledTaskTrigger -Daily -At 10am
    $settings  = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries -RunOnlyIfNetworkAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2)
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest

    try {
        Register-ScheduledTask -TaskName $AufgabenName -Action $aktion -Trigger $trigger `
            -Settings $settings -Principal $principal -Force -ErrorAction Stop | Out-Null
    } catch {
        Write-Host "  [!!] Could not set up the task: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "       Please run this script as Administrator once." -ForegroundColor Yellow
        return $false
    }

    foreach ($alt in $AlteAufgabenNamen) {
        if (Get-ScheduledTask -TaskName $alt -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $alt -Confirm:$false -ErrorAction SilentlyContinue
            Write-Host "  [OK] Removed the old task '$alt'." -ForegroundColor Green
        }
    }

    Entferne-AlteAblage

    if (Erstelle-Verknuepfung) {
        Write-Host "  [OK] Desktop shortcut created: $Verknuepfung" -ForegroundColor Green
    }
    return $true
}

function Lese-Status {
    if (-not (Test-Path $StatusDatei)) { return $null }
    try { return (Get-Content -Path $StatusDatei -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Speichere-Status($Aktualisiert, $BereitsAktuell, $Uebersprungen, $Fehler) {
    try {
        New-Item -ItemType Directory -Path $StabileAblage -Force -ErrorAction Stop | Out-Null
        [pscustomobject]@{
            Zeitpunkt      = (Get-Date).ToString("o")
            Aktualisiert   = @($Aktualisiert)
            BereitsAktuell = @($BereitsAktuell)
            Uebersprungen  = @($Uebersprungen)
            Fehler         = @($Fehler)
        } | ConvertTo-Json | Set-Content -Path $StatusDatei -Encoding UTF8 -ErrorAction Stop
    } catch {
        # Program Files is admin-only: a non-elevated manual run can't record its result.
        Write-Host "  Note: result not saved to $StatusDatei (needs Administrator rights)." -ForegroundColor DarkGray
    }
}

function Zeige-Benachrichtigung([string]$Titel, [string]$Text) {
    # Windows PowerShell 5.1 only (WinRT type projection); fails silently elsewhere.
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $t   = [Security.SecurityElement]::Escape($Titel)
        $x   = [Security.SecurityElement]::Escape($Text)
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml("<toast duration=`"long`"><visual><binding template=`"ToastGeneric`"><text>$t</text><text>$x</text></binding></visual></toast>")
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show(
            [Windows.UI.Notifications.ToastNotification]::new($xml))
    } catch { }
}

# ─── Health checks (German text, shown to end users) ─────────────────────────
# Each check returns objects with Bereich / Stufe / Text.
# Stufe: "OK" (green), "Warnung" (yellow), "Fehler" (red), "Info" (gray).

function Ergebnis([string]$Bereich, [string]$Stufe, [string]$Text) {
    return [pscustomobject]@{ Bereich = $Bereich; Stufe = $Stufe; Text = $Text }
}

function Datum($d) { return $d.ToString("dd.MM.yyyy") }

function Pruefe-Programme {
    $r = @()
    $aufgabe = Hole-Aufgabe
    $status  = Lese-Status

    if (-not $aufgabe) {
        $r += Ergebnis "Programme" "Warnung" "Automatische Programm-Updates sind nicht eingerichtet."
    }
    if ($status) {
        $zeit = [datetime]::Parse($status.Zeitpunkt)
        $tage = ((Get-Date) - $zeit).Days
        $text = "Letztes automatisches Update: $(Datum $zeit), $($zeit.ToString('HH:mm')) Uhr"
        if ($tage -gt 3) { $r += Ergebnis "Programme" "Warnung" "$text (vor $tage Tagen)" }
        else             { $r += Ergebnis "Programme" "OK" $text }
        if (@($status.Fehler).Count -gt 0) {
            $r += Ergebnis "Programme" "Fehler" "Update fehlgeschlagen: $(@($status.Fehler) -join ', ')"
        }
    } elseif ($aufgabe) {
        $r += Ergebnis "Programme" "Warnung" "Das automatische Update ist noch nie gelaufen."
    }

    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Write-Host "  Suche Programm-Updates ..." -NoNewline -ForegroundColor DarkGray
        $offen = @(Hole-Katalog-Updates)
        Write-Host ("`r" + (" " * 60) + "`r") -NoNewline
        if ($offen.Count -gt 0) {
            $liste = ($offen | ForEach-Object { "$($_.Name) ($($_.Von) -> $($_.Nach))" }) -join "; "
            $r += Ergebnis "Programme" "Warnung" "Updates verfügbar: $liste"
        } else {
            $r += Ergebnis "Programme" "OK" "Alle Programme sind aktuell."
        }
    } else {
        $r += Ergebnis "Programme" "Fehler" "winget fehlt - Programm-Updates sind nicht möglich."
    }
    return $r
}

function Pruefe-WindowsVersion {
    try {
        $cv      = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction Stop
        $build   = [int]$cv.CurrentBuildNumber
        $version = $cv.DisplayVersion
        $edition = $cv.EditionID
        $istHomePro = $edition -match '^(Core|Professional)'

        if ($build -lt 22000) {
            if ($istHomePro) {
                return Ergebnis "Windows" "Fehler" "Windows 10 ($version) erhält keine Sicherheitsupdates mehr (Support-Ende 14.10.2025). Upgrade auf Windows 11 nötig."
            }
            return Ergebnis "Windows" "Info" "Windows 10 $version ($edition) - Support-Ende für diese Edition nicht hinterlegt."
        }

        $name = "Windows 11 $version"
        if (-not $istHomePro -or -not $SupportEnde.ContainsKey($version)) {
            return Ergebnis "Windows" "Info" "$name ($edition) - Support-Ende nicht hinterlegt."
        }
        $ende = [datetime]::ParseExact($SupportEnde[$version], "yyyy-MM-dd", $null)
        $tage = ($ende - (Get-Date)).Days
        if ($tage -lt 0)  { return Ergebnis "Windows" "Fehler"  "$name - Support endete am $(Datum $ende). Bitte über Windows Update auf die neueste Version aktualisieren." }
        if ($tage -lt 90) { return Ergebnis "Windows" "Warnung" "$name - Support endet am $(Datum $ende). Bald auf die neueste Version aktualisieren." }
        return Ergebnis "Windows" "OK" "$name - unterstützt bis $(Datum $ende)"
    } catch {
        return Ergebnis "Windows" "Info" "Windows-Version konnte nicht ermittelt werden."
    }
}

function Pruefe-WindowsUpdate {
    $r = @()
    try {
        Write-Host "  Suche Windows-Updates (kann eine Minute dauern) ..." -NoNewline -ForegroundColor DarkGray
        $sucher = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
        $suche  = $sucher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
        Write-Host ("`r" + (" " * 60) + "`r") -NoNewline
        $anzahl = $suche.Updates.Count
        if ($anzahl -eq 0) {
            $r += Ergebnis "Windows Update" "OK" "Keine ausstehenden Updates."
        } else {
            $titel = @()
            for ($i = 0; $i -lt [math]::Min($anzahl, 3); $i++) { $titel += $suche.Updates.Item($i).Title }
            $rest = if ($anzahl -gt 3) { " (+ $($anzahl - 3) weitere)" } else { "" }
            $r += Ergebnis "Windows Update" "Warnung" "$anzahl Update(s) ausstehend: $($titel -join '; ')$rest"
        }
    } catch {
        Write-Host ("`r" + (" " * 60) + "`r") -NoNewline
        $r += Ergebnis "Windows Update" "Info" "Suche nicht möglich (keine Internetverbindung?)."
    }

    try {
        $letzte = (New-Object -ComObject Microsoft.Update.AutoUpdate).Results.LastInstallationSuccessDate
        if ($letzte -and $letzte.Year -gt 2000) {
            $tage = ((Get-Date) - $letzte).Days
            $text = "Letzte erfolgreiche Update-Installation: $(Datum $letzte) (vor $tage Tagen)"
            if     ($tage -gt 60) { $r += Ergebnis "Windows Update" "Fehler"  $text }
            elseif ($tage -gt 40) { $r += Ergebnis "Windows Update" "Warnung" $text }
            else                  { $r += Ergebnis "Windows Update" "OK"      $text }
        }
    } catch { }

    $neustartNoetig = (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") -or
                      (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending")
    try   { $tageAn = ((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime).Days } catch { $tageAn = 0 }
    if ($neustartNoetig) {
        $r += Ergebnis "Neustart" "Warnung" "Ein Neustart ist nötig, damit Updates fertig installiert werden. Bitte 'Neu starten' wählen."
    } elseif ($tageAn -gt 14) {
        $r += Ergebnis "Neustart" "Warnung" "Seit $tageAn Tagen nicht neu gestartet. Bitte 'Neu starten' wählen - 'Herunterfahren' zählt wegen Schnellstart nicht."
    } else {
        $r += Ergebnis "Neustart" "OK" "Letzter Neustart vor $tageAn Tagen."
    }
    return $r
}

function Pruefe-Virenschutz {
    $r = @()
    $produkte = @(Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName AntiVirusProduct -ErrorAction SilentlyContinue)
    # productState as 6 hex digits: middle byte 10/11 = on, last byte 00 = signatures current
    $aktiv = @($produkte | Where-Object { @("10", "11") -contains ('{0:X6}' -f $_.productState).Substring(2, 2) })

    if ($aktiv.Count -eq 0) {
        return @(Ergebnis "Virenschutz" "Fehler" "Kein aktiver Virenschutz gefunden!")
    }
    foreach ($p in $aktiv) {
        if (('{0:X6}' -f $p.productState).Substring(4, 2) -eq "00") {
            $r += Ergebnis "Virenschutz" "OK" "$($p.displayName) ist aktiv und aktuell."
        } else {
            $r += Ergebnis "Virenschutz" "Fehler" "$($p.displayName) ist aktiv, aber nicht aktuell."
        }
    }

    if (@($aktiv | Where-Object { $_.displayName -match "Defender" }).Count -gt 0) {
        $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
        if ($mp) {
            if (-not $mp.RealTimeProtectionEnabled) {
                $r += Ergebnis "Virenschutz" "Fehler" "Der Echtzeitschutz von Microsoft Defender ist ausgeschaltet."
            }
            if ($mp.AntivirusSignatureAge -gt 3) {
                $r += Ergebnis "Virenschutz" "Warnung" "Virendefinitionen sind $($mp.AntivirusSignatureAge) Tage alt."
            }
        }
    }
    return $r
}

function Pruefe-Firewall {
    $namen = @{ Domain = "Domäne"; Private = "Privat"; Public = "Öffentlich" }
    try {
        $fwProfile = @(Get-NetFirewallProfile -ErrorAction Stop)
    } catch {
        return Ergebnis "Firewall" "Info" "Status der Windows-Firewall konnte nicht gelesen werden."
    }
    $aus = @($fwProfile | Where-Object { "$($_.Enabled)" -ne "True" } | ForEach-Object { $namen["$($_.Name)"] })
    if ($aus.Count -eq 0) {
        return Ergebnis "Firewall" "OK" "Windows-Firewall ist für alle Netzwerke aktiv (Domäne, Privat, Öffentlich)."
    }
    $fremd = @(Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName FirewallProduct -ErrorAction SilentlyContinue |
        Where-Object { @("10", "11") -contains ('{0:X6}' -f $_.productState).Substring(2, 2) })
    if ($fremd.Count -gt 0) {
        return Ergebnis "Firewall" "OK" "Windows-Firewall teilweise aus, aber $($fremd[0].displayName) ist aktiv."
    }
    return Ergebnis "Firewall" "Fehler" "Windows-Firewall ist ausgeschaltet für: $($aus -join ', ')"
}

function Pruefe-BitLocker {
    $r = @()
    # Readable without Administrator rights (unlike Get-BitLockerVolume / manage-bde).
    $texte = @{
        1 = @("OK",      "verschlüsselt")
        2 = @("Warnung", "NICHT verschlüsselt")
        3 = @("Info",    "wird gerade verschlüsselt")
        4 = @("Warnung", "wird gerade entschlüsselt")
        5 = @("Warnung", "Verschlüsselung angehalten")
        6 = @("OK",      "verschlüsselt (gesperrt)")
        8 = @("Warnung", "Verschlüsselung vorbereitet, aber noch nicht aktiviert")
    }
    try {
        $shell     = New-Object -ComObject Shell.Application
        $laufwerke = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" -ErrorAction Stop)
        foreach ($lw in $laufwerke) {
            $wert = $shell.NameSpace("$($lw.DeviceID)\").Self.ExtendedProperty("System.Volume.BitLockerProtection")
            if ($null -ne $wert -and $texte.ContainsKey([int]$wert)) {
                $stufe = $texte[[int]$wert][0]
                # Unencrypted data drives are less critical than the system drive
                if ($stufe -eq "Warnung" -and $lw.DeviceID -ne $env:SystemDrive) { $stufe = "Info" }
                $r += Ergebnis "BitLocker" $stufe "$($lw.DeviceID) $($texte[[int]$wert][1])"
            } else {
                $r += Ergebnis "BitLocker" "Info" "$($lw.DeviceID) Verschlüsselung auf diesem Laufwerk/dieser Windows-Edition nicht verfügbar"
            }
        }
    } catch {
        $r += Ergebnis "BitLocker" "Info" "Verschlüsselungsstatus konnte nicht gelesen werden."
    }
    return $r
}

function Pruefe-Speicher {
    $r = @()
    try {
        $laufwerke = @(Get-CimInstance Win32_LogicalDisk -ErrorAction Stop |
            Where-Object { (@(2, 3) -contains $_.DriveType) -and $_.Size -gt 0 })
    } catch {
        return @(Ergebnis "Speicher" "Info" "Laufwerke konnten nicht gelesen werden.")
    }
    foreach ($lw in $laufwerke) {
        $gesamt  = $lw.Size / 1GB
        $frei    = $lw.FreeSpace / 1GB
        $prozent = [math]::Round(100 * $lw.FreeSpace / $lw.Size)
        $text = "{0,-3} {1,-14} Gesamt {2,8:N1} GB | Belegt {3,8:N1} GB | Frei {4,8:N1} GB ({5,3} %)" -f `
            $lw.DeviceID, ("$($lw.VolumeName)".Substring(0, [math]::Min(14, "$($lw.VolumeName)".Length))),
            $gesamt, ($gesamt - $frei), $frei, $prozent
        if ($prozent -lt 10) { $r += Ergebnis "Speicher" "Fehler" "$text - fast voll!" }
        else                 { $r += Ergebnis "Speicher" "OK" $text }
    }
    return $r
}

function Pruefe-Alles {
    $r  = @()
    $r += Pruefe-Programme
    $r += Pruefe-WindowsVersion
    $r += Pruefe-WindowsUpdate
    $r += Pruefe-Virenschutz
    $r += Pruefe-Firewall
    $r += Pruefe-BitLocker
    $r += Pruefe-Speicher
    return $r
}

function Zeige-Ergebnisse($Ergebnisse) {
    $farben  = @{ OK = "Green"; Warnung = "Yellow"; Fehler = "Red"; Info = "DarkGray" }
    $zeichen = @{ OK = "[OK]"; Warnung = "[!] "; Fehler = "[X] "; Info = "[i] " }
    $gruppen = [ordered]@{
        "Programme"  = @("Programme")
        "Windows"    = @("Windows", "Windows Update", "Neustart")
        "Sicherheit" = @("Virenschutz", "Firewall", "BitLocker")
        "Speicherplatz (alle Laufwerke)" = @("Speicher")
    }
    foreach ($g in $gruppen.Keys) {
        Abschnitt $g
        foreach ($e in @($Ergebnisse | Where-Object { $gruppen[$g] -contains $_.Bereich })) {
            Write-Host ("  {0} {1}" -f $zeichen[$e.Stufe], $e.Text) -ForegroundColor $farben[$e.Stufe]
        }
    }
}

# ─── Prerequisites ──────────────────────────────────────────────────────────

if ($env:OS -ne "Windows_NT") {
    Write-Host "ERROR: This script is Windows-only." -ForegroundColor Red
    exit 1
}

if ($Unregister) {
    foreach ($name in @($AufgabenName) + $AlteAufgabenNamen) {
        if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $name -Confirm:$false
            Write-Host "  [OK] Task '$name' removed." -ForegroundColor Green
        }
    }
    foreach ($datei in @($StabilesSkript, $StatusDatei, $Verknuepfung)) {
        if (Test-Path $datei) {
            Remove-Item -Path $datei -Force -ErrorAction SilentlyContinue
            if (Test-Path $datei) {
                Write-Host "  [!!] Could not remove $datei (run as Administrator)." -ForegroundColor Red
            } else {
                Write-Host "  [OK] Removed $datei" -ForegroundColor Green
            }
        }
    }
    if ((Test-Path $StabileAblage) -and -not (Get-ChildItem $StabileAblage -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -Path $StabileAblage -Force -ErrorAction SilentlyContinue
    }
    Entferne-AlteAblage
    exit 0
}

if ($Status) {
    $task = Hole-Aufgabe
    if (-not $task) {
        Write-Host "  No daily task registered." -ForegroundColor Yellow
        Write-Host "  Set one up with: .\02_update-windows.ps1 -Register" -ForegroundColor DarkGray
        foreach ($alt in $AlteAufgabenNamen) {
            if (Get-ScheduledTask -TaskName $alt -ErrorAction SilentlyContinue) {
                Write-Host "  [!!] Old task '$alt' still exists - -Register replaces it." -ForegroundColor Yellow
            }
        }
        exit 0
    }

    $info       = $task | Get-ScheduledTaskInfo
    $argumente  = $task.Actions | Select-Object -First 1 -ExpandProperty Arguments
    $skriptPfad = $null
    if ($argumente -match '-File\s+"([^"]+)"') { $skriptPfad = $Matches[1] }

    Write-Host "  [OK] Daily task is registered: $AufgabenName" -ForegroundColor Green
    Write-Host "       State:       $($task.State)"
    Write-Host "       Script path: $skriptPfad"
    if ($skriptPfad -and -not (Test-Path $skriptPfad)) {
        Write-Host "       [!!] This file no longer exists - the task will fail silently until it's restored or removed with -Unregister." -ForegroundColor Red
    }
    Write-Host "       Last run:    $($info.LastRunTime)  (result code: $($info.LastTaskResult))"
    Write-Host "       Next run:    $($info.NextRunTime)"
    Write-Host "       Shortcut:    $(if (Test-Path $Verknuepfung) { $Verknuepfung } else { 'missing (re-run -Register)' })"

    $st = Lese-Status
    if ($st) {
        Write-Host "       Last result: $($st.Zeitpunkt) - updated: $(@($st.Aktualisiert).Count), failed: $(@($st.Fehler).Count)"
        if (@($st.Fehler).Count -gt 0) {
            Write-Host "       Failed:      $(@($st.Fehler) -join ', ')" -ForegroundColor Red
        }
    }
    exit 0
}

# ─── PC-Check (end-user view, German) ───────────────────────────────────────

if ($Check) {
    Clear-Host
    Write-Host ""
    Write-Host "  +------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host "  |      PC-Check                                              |" -ForegroundColor Cyan
    Write-Host "  +------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Der Computer wird geprüft. Das dauert etwa 1-2 Minuten ..." -ForegroundColor White
    Write-Host ""

    $ergebnisse = @(Pruefe-Alles)
    Zeige-Ergebnisse $ergebnisse

    $fehler   = @($ergebnisse | Where-Object { $_.Stufe -eq "Fehler" })
    $warnung  = @($ergebnisse | Where-Object { $_.Stufe -eq "Warnung" })

    Abschnitt "Ergebnis"
    if ($fehler.Count -gt 0) {
        Write-Host "  [X]  Es gibt $($fehler.Count) Problem(e), die behoben werden sollten." -ForegroundColor Red
        Write-Host "       Wenn du nicht weiterweißt: Bildschirmfoto machen und an deinen Ansprechpartner schicken." -ForegroundColor Red
    } elseif ($warnung.Count -gt 0) {
        Write-Host "  [!]  Im Großen und Ganzen in Ordnung - $($warnung.Count) Hinweis(e) beachten." -ForegroundColor Yellow
    } else {
        Write-Host "  [OK] Alles in Ordnung!" -ForegroundColor Green
    }

    # Offer the fixes the user can trigger themselves
    $programmUpdates = @($ergebnisse | Where-Object {
        $_.Bereich -eq "Programme" -and $_.Stufe -ne "OK" -and $_.Text -match "^(Updates verfügbar|Update fehlgeschlagen)" })
    if ($programmUpdates.Count -gt 0) {
        Write-Host ""
        $antwort = Read-Host "  Programm-Updates jetzt installieren? (J/N)"
        if ($antwort -match "^[jJyY]$") {
            $aufgabe = Hole-Aufgabe
            if ($aufgabe) {
                # Starting the user's own "highest privileges" task needs no UAC prompt.
                Write-Host "  Updates werden installiert, bitte warten (bis zu 15 Minuten) ..." -ForegroundColor Cyan
                $vorher = (Get-Date).AddSeconds(-5)
                Start-ScheduledTask -TaskName $AufgabenName
                $ende = (Get-Date).AddMinutes(20)
                do {
                    Start-Sleep -Seconds 5
                    $zustand = (Hole-Aufgabe).State
                } while ("$zustand" -eq "Running" -and (Get-Date) -lt $ende)
                $st = Lese-Status
                if ($st -and [datetime]::Parse($st.Zeitpunkt) -gt $vorher) {
                    if (@($st.Aktualisiert).Count -gt 0) { Write-Host "  [OK] Aktualisiert: $(@($st.Aktualisiert) -join ', ')" -ForegroundColor Green }
                    if (@($st.Fehler).Count -gt 0)       { Write-Host "  [X]  Fehlgeschlagen: $(@($st.Fehler) -join ', ')" -ForegroundColor Red }
                    if (@($st.Aktualisiert).Count -eq 0 -and @($st.Fehler).Count -eq 0) { Write-Host "  [OK] Alles war bereits aktuell." -ForegroundColor Green }
                } else {
                    Write-Host "  [!]  Das Update läuft noch oder konnte nicht gestartet werden. Bitte später erneut prüfen." -ForegroundColor Yellow
                }
            } else {
                # No task registered: run a visible, elevated update (one UAC prompt).
                try {
                    Start-Process -FilePath $PowerShellExe -Verb RunAs -Wait `
                        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
                } catch {
                    Write-Host "  [X]  Update wurde abgebrochen." -ForegroundColor Red
                }
            }
        }
    }

    $windowsHinweis = @($ergebnisse | Where-Object {
        @("Windows Update", "Neustart", "Windows") -contains $_.Bereich -and @("Warnung", "Fehler") -contains $_.Stufe })
    if ($windowsHinweis.Count -gt 0) {
        Write-Host ""
        $antwort = Read-Host "  Windows Update öffnen, um Updates/Neustart zu erledigen? (J/N)"
        if ($antwort -match "^[jJyY]$") { Start-Process "ms-settings:windowsupdate" }
    }

    Write-Host ""
    Read-Host "  Enter drücken zum Beenden"
    exit 0
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host ""
    Write-Host "  ERROR: winget not found." -ForegroundColor Red
    Write-Host "  Please install: https://aka.ms/getwinget" -ForegroundColor Yellow
    Write-Host ""
    if ($Silent) { Zeige-Benachrichtigung "PC-Check: Bitte prüfen" "winget fehlt - Programm-Updates sind nicht möglich." }
    exit 1
}

if ($Register) {
    if (Registriere-Aufgabe) {
        Write-Host "  [OK] Daily task set up (every day, 10:00 AM; catches up if the PC was off)." -ForegroundColor Green
        Write-Host "       Running from a stable copy at: $StabilesSkript" -ForegroundColor DarkGray
    }
    exit 0
}

# ─── Header ──────────────────────────────────────────────────────────────────

if (-not $Silent) {
    Clear-Host
    Write-Host ""
    Write-Host "  +------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host "  |      Program Update  -  Windows                            |" -ForegroundColor Cyan
    Write-Host "  +------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Updates only the catalog programs from 01_install-windows.ps1," -ForegroundColor DarkGray
    Write-Host "  not every winget package on this machine." -ForegroundColor DarkGray
}

# ─── Update ──────────────────────────────────────────────────────────────────

Abschnitt "Update Running"
Write-Host ""

$Aktualisiert   = [System.Collections.ArrayList]::new()
$BereitsAktuell = [System.Collections.ArrayList]::new()
$Uebersprungen  = [System.Collections.ArrayList]::new()
$Fehler         = [System.Collections.ArrayList]::new()

foreach ($p in $Programme) {
    Write-Host "  Checking/updating $($p.Name) ..." -NoNewline -ForegroundColor DarkGray
    $code = Winget-Aktualisiere $p.ID

    if ($code -eq $NichtInstalliertCode) {
        Write-Host "`r  [--] $($p.Name.PadRight(24)) not installed         " -ForegroundColor DarkGray
        [void]$Uebersprungen.Add($p.Name)
    } elseif ($code -eq 0) {
        Write-Host "`r  [OK] $($p.Name.PadRight(24)) updated               " -ForegroundColor Green
        [void]$Aktualisiert.Add($p.Name)
    } elseif ($NeustartCodes -contains $code) {
        Write-Host "`r  [OK] $($p.Name.PadRight(24)) updated (reboot needed)" -ForegroundColor Green
        [void]$Aktualisiert.Add("$($p.Name) (reboot required)")
    } elseif ($OkCodes -contains $code) {
        Write-Host "`r  [OK] $($p.Name.PadRight(24)) already up to date    " -ForegroundColor Green
        [void]$BereitsAktuell.Add($p.Name)
    } else {
        Write-Host "`r  [!!] $($p.Name.PadRight(24)) failed (code: $code)" -ForegroundColor Red
        [void]$Fehler.Add($p.Name)
    }
}

Speichere-Status $Aktualisiert $BereitsAktuell $Uebersprungen $Fehler

# ─── Unattended run: health check + notification only if something is red ───

if ($Silent) {
    $probleme = @(Pruefe-Alles | Where-Object { $_.Stufe -eq "Fehler" })
    if ($probleme.Count -gt 0) {
        $kurz = @($probleme | Select-Object -First 2 | ForEach-Object { $_.Text }) -join " "
        Zeige-Benachrichtigung "PC-Check: $($probleme.Count) Problem(e) gefunden" `
            "$kurz Details: 'PC-Check' auf dem Desktop doppelklicken."
    }
    exit 0
}

# ─── Final report ────────────────────────────────────────────────────────────

Abschnitt "Final Report"
Write-Host ""

if ($Aktualisiert.Count -gt 0) {
    Write-Host "  Updated:" -ForegroundColor Green
    foreach ($n in $Aktualisiert) { Write-Host "    [OK] $n" -ForegroundColor Green }
    Write-Host ""
}

if ($BereitsAktuell.Count -gt 0) {
    Write-Host "  Already up to date: $($BereitsAktuell -join ', ')" -ForegroundColor DarkGray
    Write-Host ""
}

if ($Uebersprungen.Count -gt 0) {
    Write-Host "  Not installed (skipped): $($Uebersprungen -join ', ')" -ForegroundColor DarkGray
    Write-Host ""
}

if ($Fehler.Count -gt 0) {
    Write-Host "  Failed:" -ForegroundColor Red
    foreach ($n in $Fehler) { Write-Host "    [!!] $n" -ForegroundColor Red }
    Write-Host ""
    Write-Host "  Tip: run the script as Administrator or" -ForegroundColor Yellow
    Write-Host "       check your internet connection." -ForegroundColor Yellow
    Write-Host ""
}

if ($Fehler.Count -eq 0) {
    Write-Host "  All updates completed successfully!" -ForegroundColor Green
}

# ─── Offer daily execution ──────────────────────────────────────────────────

Write-Host ""
Write-Host ("  " + ("-" * 56)) -ForegroundColor DarkGray

if (Hole-Aufgabe) {
    Write-Host ""
    Write-Host "  Note: daily automatic execution is already set up." -ForegroundColor DarkGray
    Write-Host "        Check it with:  .\02_update-windows.ps1 -Status" -ForegroundColor DarkGray
    Write-Host "        Remove it with: .\02_update-windows.ps1 -Unregister" -ForegroundColor DarkGray
} else {
    Write-Host ""
    $antwort = Read-Host "  Run this update automatically every day and add a 'PC-Check' desktop shortcut? (Y/N)"
    if ($antwort -match "^[yY]$") {
        if (Registriere-Aufgabe) {
            Write-Host "  [OK] Daily task set up (every day, 10:00 AM; catches up if the PC was off)." -ForegroundColor Green
            Write-Host "       Running from a stable copy at: $StabilesSkript" -ForegroundColor DarkGray
            Write-Host "       Remove it with: .\02_update-windows.ps1 -Unregister" -ForegroundColor DarkGray
        }
    }
}

Write-Host ""
Read-Host "  Enter to exit"
