<#
.SYNOPSIS
Richtet das Startskript als geplante Aufgabe ein, die bei jedem Windows-Start als SYSTEM laeuft.

.DESCRIPTION
Muss in einer PowerShell mit Administratorrechten ausgefuehrt werden.
Die Aufgabe startet 2 Minuten nach dem Systemstart (Zeit fuer Netzwerk und Dienste) und fuehrt
10020115_Win_S_Startup.ps1 aus: Updates installieren sowie Hintergrund und Sperrbildschirm setzen.
Ein erneuter Aufruf ersetzt eine vorhandene Aufgabe.

.PARAMETER TaskName
Name der geplanten Aufgabe. Standard: "Windows-Startskript"

.PARAMETER ScriptPath
Pfad zum Startskript. Standard: C:\Users\Public\10020115_WinScripts\Win11_C\Software\Scripte\StartUp\10020115_Win_S_Startup.ps1

.PARAMETER Sperren
Startskript mit -Sperren aufrufen: Benutzer koennen Hintergrund und Sperrbildschirm nicht aendern.
#>

#Requires -Version 5.1
#Requires -RunAsAdministrator

param(
    [string]$TaskName   = "Windows-Startskript",
    [string]$ScriptPath = "C:\Users\Public\10020115_WinScripts\Win11_C\Software\Scripte\StartUp\10020115_Win_S_Startup.ps1",
    [switch]$Sperren
)

$ErrorActionPreference = "Stop"

Import-Module (Join-Path $PSScriptRoot '..\Common.psm1') -ErrorAction Stop

# Die Aufgabe laeuft als SYSTEM: Nur Administratoren duerfen die Skripte aendern
Protect-ScriptOrdner

if (-not (Test-Path -LiteralPath $ScriptPath)) {
    Write-Warning "Startskript nicht gefunden: $ScriptPath"
    Write-Warning "Die Aufgabe wird trotzdem angelegt; das Skript muss spaetestens zum naechsten Start dort liegen."
}

$argumente = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""
if ($Sperren) { $argumente += " -Sperren" }

$aktion    = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argumente
$ausloeser = New-ScheduledTaskTrigger -AtStartup
$ausloeser.Delay = "PT2M"
$konto     = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
$einstellungen = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 3)

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $aktion `
    -Trigger $ausloeser `
    -Principal $konto `
    -Settings $einstellungen `
    -Description "Updates und Personalisierung beim Windows-Start" `
    -Force | Out-Null

Get-ScheduledTask -TaskName $TaskName |
    Select-Object TaskName, State, @{Name = 'Konto'; Expression = { $_.Principal.UserId }} |
    Format-List

Write-Host "Aufgabe '$TaskName' registriert. Sie startet beim naechsten Systemstart."
Write-Host "Sofort testen: Start-ScheduledTask -TaskName '$TaskName'"
