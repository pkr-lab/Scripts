function Test-IsAdmin {
    $identitaet = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal  = [Security.Principal.WindowsPrincipal]::new($identitaet)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-InstalledProgram {
    $pfade = @(
        "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall",
        "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
    )

    foreach ($pfad in $pfade) {
        if (-not (Test-Path $pfad)) {
            Write-Verbose "Registry-Pfad nicht gefunden: $pfad"
            continue
        }
        Get-ChildItem -Path $pfad -ErrorAction SilentlyContinue | ForEach-Object {
            $eintrag = Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue |
                Select-Object -Property DisplayName, DisplayVersion, Publisher, InstallDate
            if ($eintrag -and $eintrag.DisplayName) {
                [PSCustomObject]@{
                    Name        = $eintrag.DisplayName
                    Version     = $eintrag.DisplayVersion
                    Publisher   = $eintrag.Publisher
                    InstallDate = $eintrag.InstallDate
                }
            }
        }
    }
}

function Protect-ScriptOrdner {
    param([string]$Pfad = 'C:\Users\Public\10020115_WinScripts')

    $logs = Join-Path $Pfad 'Logs'
    foreach ($ordner in $Pfad, $logs) {
        if (-not (Test-Path -LiteralPath $ordner)) {
            New-Item -Path $ordner -ItemType Directory -Force | Out-Null
        }
        if ((Get-Item -LiteralPath $ordner -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "$ordner ist eine Verknuepfung und wird nicht verwendet."
        }
    }

    # Feste SIDs statt Gruppennamen, damit es auf jeder Windows-Sprache funktioniert
    $system   = '*S-1-5-18'
    $admins   = '*S-1-5-32-544'
    $benutzer = '*S-1-5-32-545'
    $schritte = @(
        , @($Pfad, '/setowner', $admins, '/T', '/C', '/L', '/Q')
        , @($Pfad, '/reset', '/L', '/Q')
        , @($Pfad, '/inheritance:r', '/grant:r', "${system}:(OI)(CI)F", "${admins}:(OI)(CI)F", "${benutzer}:(OI)(CI)RX", '/Q')
        , @((Join-Path $Pfad '*'), '/reset', '/T', '/C', '/L', '/Q')
        # Benutzer duerfen in Logs schreiben, den Ordner selbst aber nicht loeschen
        , @($logs, '/grant', "${benutzer}:(OI)(CI)(IO)M", "${benutzer}:(RX,WD,AD)", '/L', '/Q')
    )
    foreach ($argumente in $schritte) {
        & icacls.exe @argumente | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Rechte konnten nicht gesetzt werden: icacls $($argumente -join ' ')"
        }
    }

    # Nicht loeschbare Datei: Ein Ordner mit Inhalt laesst sich nicht in eine Verknuepfung umwandeln
    $marke = Join-Path $logs '.geschuetzt'
    if (-not (Test-Path -LiteralPath $marke)) {
        New-Item -Path $marke -ItemType File -Force | Out-Null
    }
    & icacls.exe $marke /inheritance:r /grant:r "${system}:F" "${admins}:F" "${benutzer}:R" /Q | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "Rechte konnten nicht gesetzt werden: $marke"
    }
}

function Test-ScriptOrdnerGeschuetzt {
    param([string]$Pfad = 'C:\Users\Public\10020115_WinScripts')

    if (-not (Test-Path -LiteralPath $Pfad)) { return $false }

    $vertraut  = 'S-1-5-18', 'S-1-5-32-544'
    $schreiben = [Security.AccessControl.FileSystemRights]'CreateFiles, CreateDirectories, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
    $acl = Get-Acl -LiteralPath $Pfad
    if (-not $acl.AreAccessRulesProtected) { return $false }
    if ($vertraut -notcontains $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value) { return $false }

    $fremd = @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) |
        Where-Object {
            $_.AccessControlType -eq 'Allow' -and
            $vertraut -notcontains $_.IdentityReference.Value -and
            ($_.FileSystemRights -band $schreiben)
        })
    return $fremd.Count -eq 0
}

function Initialize-PackageInfrastructure {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    } catch {
        Write-Verbose "TLS 1.2 konnte nicht gesetzt werden: $($_.Exception.Message)"
    }

    try {
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers -ErrorAction Stop | Out-Null
    } catch {
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser -ErrorAction Stop | Out-Null
    }

    try {
        $galerie = Get-PSRepository -Name 'PSGallery' -ErrorAction Stop
        if ($galerie.InstallationPolicy -ne 'Trusted') {
            Set-PSRepository -Name 'PSGallery' -InstallationPolicy Trusted -ErrorAction Stop
        }
    } catch {
        Register-PSRepository -Default -ErrorAction Stop
        Set-PSRepository -Name 'PSGallery' -InstallationPolicy Trusted -ErrorAction Stop
    }
}

function Get-Konfiguration {
    param(
        [string[]]$Pflichtwert = @(),
        [switch]$Optional,
        [string]$Pfad = (Join-Path $PSScriptRoot 'Konfiguration.psd1')
    )

    if (-not (Test-Path -LiteralPath $Pfad)) {
        if ($Optional) { return @{} }
        throw "Konfigurationsdatei fehlt: $Pfad (Vorlage: Konfiguration.example.psd1)"
    }

    $konfiguration = Import-PowerShellDataFile -LiteralPath $Pfad
    $fehlend = @($Pflichtwert | Where-Object {
        $wert = [string]$konfiguration[$_]
        [string]::IsNullOrWhiteSpace($wert) -or $wert -match '^<.*>$'
    })
    if ($fehlend.Count -gt 0) {
        throw "Konfigurationsdatei $Pfad ohne Wert fuer: $($fehlend -join ', ')"
    }
    return $konfiguration
}

Export-ModuleMember -Function Test-IsAdmin, Get-InstalledProgram, Initialize-PackageInfrastructure, Get-Konfiguration, Protect-ScriptOrdner, Test-ScriptOrdnerGeschuetzt
