<#
.SYNOPSIS
Beim Windows-Start: Updates installieren und Hintergrund sowie Sperrbildschirm setzen.

.DESCRIPTION
Gedacht fuer die geplante Aufgabe aus Ausfuehrung\StartupTaskInstall.ps1 (Trigger
"Beim Systemstart", Konto SYSTEM). Das Skript liegt im StartUp-Ordner und wird deshalb
nicht zusaetzlich vom Watchdog gestartet.

Schritte:
  1. Hintergrund und Sperrbildschirm setzen (ohne Netzwerk moeglich)
  2. Windows-Updates inklusive optionaler Updates und Treiber (PSWindowsUpdate, Microsoft Update)
  3. Store-App-Updates anstossen
  4. Software-Updates fuer alle per winget bekannten Programme

Hintergrund und Sperrbildschirm wirken ab der naechsten Anmeldung. Windows wird nicht
automatisch neu gestartet; ein noetiger Neustart wird nur ins Log geschrieben.

.PARAMETER Hintergrund
Pfad zum Desktop-Hintergrundbild.

.PARAMETER Sperrbildschirm
Pfad zum Sperrbildschirmbild.

.PARAMETER Sperren
Verhindert zusaetzlich, dass Benutzer Hintergrund und Sperrbildschirm aendern.

.PARAMETER KeineUpdates
Ueberspringt alle Update-Schritte.

.PARAMETER KeinePersonalisierung
Ueberspringt Hintergrund und Sperrbildschirm.
#>

#Requires -Version 5.1
#Requires -RunAsAdministrator

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '')]
[CmdletBinding()]
param(
    [string]$Hintergrund     = 'C:\Users\Public\10020115_WinScripts\Win11_C\Bilder\Hintergrund\Desktop.png',
    [string]$Sperrbildschirm = 'C:\Users\Public\10020115_WinScripts\Win11_C\Bilder\Hintergrund\Sperrbildschirm.png',
    [switch]$Sperren,
    [switch]$KeineUpdates,
    [switch]$KeinePersonalisierung
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot '..\Logging.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot '..\Common.psm1') -ErrorAction Stop

$script:Fehlerliste = [System.Collections.Generic.List[string]]::new()

# ---------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------

function Invoke-Schritt {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$Aktion
    )

    Write-Log -Level INFO -Message "=== $Name ==="
    try {
        & $Aktion
    } catch {
        Write-Log -Level ERROR -Message "$Name fehlgeschlagen: $($_.Exception.Message)"
        $script:Fehlerliste.Add($Name)
    }
}

function Test-Internetverbindung {
    param(
        [int]$Versuche = 10,
        [int]$WartezeitSekunden = 15
    )

    for ($i = 1; $i -le $Versuche; $i++) {
        try {
            $antwort = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 10
            if ($antwort.StatusCode -eq 200) {
                Write-Log -Level INFO -Message "Internetverbindung erkannt (Versuch $i/$Versuche)."
                return $true
            }
        } catch {
            Write-Log -Level WARN -Message "Keine Internetverbindung (Versuch $i/$Versuche): $($_.Exception.Message)"
        }
        if ($i -lt $Versuche) { Start-Sleep -Seconds $WartezeitSekunden }
    }
    return $false
}

function Set-RegistryWert {
    param(
        [Parameter(Mandatory)][string]$Pfad,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Wert,
        [ValidateSet('String', 'DWord')][string]$Typ = 'String'
    )

    if (-not (Test-Path -LiteralPath $Pfad)) {
        New-Item -Path $Pfad -Force | Out-Null
    }
    New-ItemProperty -LiteralPath $Pfad -Name $Name -Value $Wert -PropertyType $Typ -Force | Out-Null
}

# ---------------------------------------------------------
# Hintergrund und Sperrbildschirm
# ---------------------------------------------------------

function Set-HintergrundInHive {
    param(
        [Parameter(Mandatory)][string]$HivePfad,
        [Parameter(Mandatory)][string]$Bild,
        [Parameter(Mandatory)][bool]$Sperren
    )

    $desktop     = "$HivePfad\Control Panel\Desktop"
    $richtlinie  = "$HivePfad\Software\Microsoft\Windows\CurrentVersion\Policies\System"
    $activeDesk  = "$HivePfad\Software\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop"

    # Wallpaper-Stil 10 = Ausfuellen, TileWallpaper 0 = nicht kacheln
    Set-RegistryWert -Pfad $desktop -Name 'Wallpaper'      -Wert $Bild
    Set-RegistryWert -Pfad $desktop -Name 'WallpaperStyle' -Wert '10'
    Set-RegistryWert -Pfad $desktop -Name 'TileWallpaper'  -Wert '0'

    if ($Sperren) {
        Set-RegistryWert -Pfad $richtlinie -Name 'Wallpaper'           -Wert $Bild
        Set-RegistryWert -Pfad $richtlinie -Name 'WallpaperStyle'      -Wert '10'
        Set-RegistryWert -Pfad $activeDesk -Name 'NoChangingWallPaper' -Wert 1 -Typ DWord
    } else {
        Remove-ItemProperty -LiteralPath $richtlinie -Name 'Wallpaper', 'WallpaperStyle' -ErrorAction SilentlyContinue
        Remove-ItemProperty -LiteralPath $activeDesk -Name 'NoChangingWallPaper' -ErrorAction SilentlyContinue
    }
}

function Set-HintergrundFuerAlleBenutzer {
    param(
        [Parameter(Mandatory)][string]$Bild,
        [Parameter(Mandatory)][bool]$Sperren
    )

    if (-not (Test-Path -LiteralPath $Bild -PathType Leaf)) {
        throw "Hintergrundbild nicht gefunden: $Bild"
    }

    # Angemeldete Benutzer: Hive ist bereits unter HKEY_USERS geladen
    $geladen = @(Get-ChildItem -Path 'Registry::HKEY_USERS' |
        Where-Object { $_.PSChildName -match '^S-1-5-21-\d+-\d+-\d+-\d+$' })
    $geladeneSids = @($geladen | ForEach-Object { $_.PSChildName })

    foreach ($hive in $geladen) {
        Set-HintergrundInHive -HivePfad "Registry::HKEY_USERS\$($hive.PSChildName)" -Bild $Bild -Sperren $Sperren
        Write-Log -Level INFO -Message "Hintergrund gesetzt (angemeldet): $($hive.PSChildName)"
    }

    # Alle anderen lokalen Profile plus Standardprofil fuer neue Benutzer: NTUSER.DAT temporaer laden
    $ziele = @(Get-CimInstance -ClassName Win32_UserProfile |
        Where-Object {
            -not $_.Special -and $_.SID -match '^S-1-5-21-' -and $_.LocalPath -and
            ($geladeneSids -notcontains $_.SID)
        } |
        ForEach-Object { @{ Name = $_.SID; Datei = Join-Path $_.LocalPath 'NTUSER.DAT' } })
    $ziele += @{ Name = 'Standardprofil'; Datei = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT' }

    $zaehler = 0
    foreach ($ziel in $ziele) {
        if (-not (Test-Path -LiteralPath $ziel.Datei -PathType Leaf)) {
            Write-Log -Level WARN -Message "NTUSER.DAT nicht gefunden, uebersprungen: $($ziel.Name)"
            continue
        }

        $zaehler++
        $hiveName = "StartupTemp$zaehler"
        & reg.exe load "HKU\$hiveName" $ziel.Datei | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Log -Level WARN -Message "Hive konnte nicht geladen werden (Profil in Benutzung?): $($ziel.Name)"
            continue
        }

        try {
            Set-HintergrundInHive -HivePfad "Registry::HKEY_USERS\$hiveName" -Bild $Bild -Sperren $Sperren
            Write-Log -Level INFO -Message "Hintergrund gesetzt (Profil): $($ziel.Name)"
        } finally {
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
            & reg.exe unload "HKU\$hiveName" | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Log -Level WARN -Message "Hive konnte nicht entladen werden: $($ziel.Name)"
            }
        }
    }
}

function Set-Sperrbildschirm {
    param(
        [Parameter(Mandatory)][string]$Bild,
        [Parameter(Mandatory)][bool]$Sperren
    )

    if (-not (Test-Path -LiteralPath $Bild -PathType Leaf)) {
        throw "Sperrbildschirmbild nicht gefunden: $Bild"
    }

    $richtlinie = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
    $csp        = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'

    # Gruppenrichtlinie (greift bei Enterprise/Education)
    Set-RegistryWert -Pfad $richtlinie -Name 'LockScreenImage' -Wert $Bild
    if ($Sperren) {
        Set-RegistryWert -Pfad $richtlinie -Name 'NoChangingLockScreen' -Wert 1 -Typ DWord
    } else {
        Remove-ItemProperty -LiteralPath $richtlinie -Name 'NoChangingLockScreen' -ErrorAction SilentlyContinue
    }

    # PersonalizationCSP (greift auch bei Pro)
    Set-RegistryWert -Pfad $csp -Name 'LockScreenImagePath'   -Wert $Bild
    Set-RegistryWert -Pfad $csp -Name 'LockScreenImageUrl'    -Wert $Bild
    Set-RegistryWert -Pfad $csp -Name 'LockScreenImageStatus' -Wert 1 -Typ DWord

    Write-Log -Level INFO -Message "Sperrbildschirm gesetzt: $Bild"
}

# ---------------------------------------------------------
# Updates
# ---------------------------------------------------------

function Install-SystemUpdate {
    if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
        Write-Log -Level INFO -Message 'PSWindowsUpdate nicht gefunden - wird installiert...'
        Initialize-PackageInfrastructure
        Install-Module -Name PSWindowsUpdate -Force -Scope AllUsers
    }
    Import-Module PSWindowsUpdate -ErrorAction Stop

    # Microsoft Update als Quelle registrieren (Office, Treiber, optionale Updates)
    try {
        Add-WUServiceManager -ServiceID '7971f918-a847-4430-9279-4a52d1efe18d' -Confirm:$false | Out-Null
    } catch {
        Write-Log -Level WARN -Message "Microsoft Update konnte nicht registriert werden: $($_.Exception.Message)"
    }

    $verfuegbar = @(Get-WindowsUpdate -MicrosoftUpdate)
    if ($verfuegbar.Count -eq 0) {
        Write-Log -Level INFO -Message 'Keine Windows-Updates verfuegbar.'
        return
    }

    Write-Log -Level INFO -Message "Gefundene Updates: $($verfuegbar.Count)"
    foreach ($update in $verfuegbar) {
        Write-Log -Level INFO -Message "  - $($update.Title)"
    }

    $ergebnis = @(Install-WindowsUpdate -MicrosoftUpdate -AcceptAll -IgnoreReboot)
    foreach ($eintrag in $ergebnis) {
        Write-Log -Level INFO -Message "Update: $($eintrag.Title) | Ergebnis: $($eintrag.Result)"
    }

    if (Get-WURebootStatus -Silent) {
        Write-Log -Level WARN -Message 'Ein Neustart ist erforderlich, um die Updates abzuschliessen.'
    }
}

function Start-StoreAppUpdate {
    # Loest die Update-Suche des Microsoft Stores fuer alle Apps aus (laeuft danach im Hintergrund)
    $verwaltung = Get-CimInstance -Namespace 'root\cimv2\mdm\dmmap' -ClassName 'MDM_EnterpriseModernAppManagement_AppManagement01'
    Invoke-CimMethod -InputObject $verwaltung -MethodName 'UpdateScanMethod' | Out-Null
    Write-Log -Level INFO -Message 'Store-App-Updates angestossen.'
}

function Get-WingetPfad {
    $befehl = Get-Command -Name winget.exe -ErrorAction SilentlyContinue
    if ($befehl) { return $befehl.Source }

    # Als SYSTEM steht winget nicht im PATH; neueste Version im App-Installer-Paket suchen
    $muster = Join-Path $env:ProgramFiles 'WindowsApps\Microsoft.DesktopAppInstaller_*__8wekyb3d8bbwe\winget.exe'
    $kandidaten = @(Get-ChildItem -Path $muster -ErrorAction SilentlyContinue |
        Sort-Object -Property { [version](($_.Directory.Name -split '_')[1]) } -Descending)
    if ($kandidaten.Count -gt 0) { return $kandidaten[0].FullName }
    return $null
}

function Update-Software {
    $winget = Get-WingetPfad
    if (-not $winget) {
        Write-Log -Level WARN -Message 'winget nicht gefunden - Software-Updates werden uebersprungen.'
        return
    }
    Write-Log -Level INFO -Message "winget: $winget"

    # Native Ausgabe auf stderr darf hier nicht als Fehler abbrechen
    $ErrorActionPreference = 'Continue'

    & $winget source update --disable-interactivity 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Log -Level WARN -Message "winget source update beendet mit Exit-Code $LASTEXITCODE."
    }

    & $winget upgrade --all --silent --include-unknown --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 |
        Where-Object { "$_" -match '[A-Za-z]{3}' } |
        ForEach-Object { Write-Log -Level INFO -Message "winget: $_" }

    if ($LASTEXITCODE -eq 0) {
        Write-Log -Level INFO -Message 'Software-Updates abgeschlossen.'
    } else {
        Write-Log -Level WARN -Message "winget upgrade beendet mit Exit-Code $LASTEXITCODE (einzelne Pakete evtl. nicht aktualisiert)."
    }
}

# ---------------------------------------------------------
# Ablauf
# ---------------------------------------------------------

Initialize-Logger -Level 'INFO' -ConsoleOutput ([Environment]::UserInteractive) -MaxSizeMB 10 `
    -FileName "startup_$(Get-Date -Format 'yyyy-MM-dd_HH-mm-ss').log"
Write-Log -Level INFO -Message 'Startskript gestartet.'

if (-not $KeinePersonalisierung) {
    Invoke-Schritt -Name 'Hintergrund' -Aktion {
        Set-HintergrundFuerAlleBenutzer -Bild $Hintergrund -Sperren ([bool]$Sperren)
    }
    Invoke-Schritt -Name 'Sperrbildschirm' -Aktion {
        Set-Sperrbildschirm -Bild $Sperrbildschirm -Sperren ([bool]$Sperren)
    }
}

if (-not $KeineUpdates) {
    if (Test-Internetverbindung) {
        Invoke-Schritt -Name 'Windows-Updates' -Aktion { Install-SystemUpdate }
        Invoke-Schritt -Name 'Store-Apps'      -Aktion { Start-StoreAppUpdate }
        Invoke-Schritt -Name 'Software-Updates' -Aktion { Update-Software }
    } else {
        Write-Log -Level ERROR -Message 'Keine Internetverbindung - Updates uebersprungen.'
        $script:Fehlerliste.Add('Internetverbindung')
    }
}

if ($script:Fehlerliste.Count -gt 0) {
    Write-Log -Level ERROR -Message "Startskript mit Fehlern beendet: $($script:Fehlerliste -join ', ')"
    Close-Logger
    exit 1
}

Write-Log -Level INFO -Message 'Startskript erfolgreich beendet.'
Close-Logger
