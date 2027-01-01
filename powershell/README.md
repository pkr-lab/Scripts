# PowerShell

Skriptsammlung für die Windows-Administration der DLRG-Jugend Andernach: Updates, Richtlinien, Personalisierung, Inventur und Monitoring. Ein Watchdog kopiert die Skripte bei jeder Anmeldung aus einer Sync-Quelle und führt sie aus.

## Quickstart

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\Ausfuehrung\WatchDogInstall.ps1
```

Zuerst `.\Ausfuehrung\StartupTaskInstall.ps1` als Administrator (schützt den Skriptordner), dann den Watchdog als normaler Benutzer einrichten. Dieser Benutzer braucht lokale Administratorrechte. Skripte mit Systemzugriff vorher in einer Testumgebung prüfen.

## Dokumentation

[Überblick](https://github.com/pkr-lab/docs/blob/main/PowerShell/index.md) · [Installation](https://github.com/pkr-lab/docs/blob/main/PowerShell/00000_Einrichtung/00001_Installation.md) · [Konfiguration](https://github.com/pkr-lab/docs/blob/main/PowerShell/00000_Einrichtung/00002_Konfiguration.md) · [Nutzung](https://github.com/pkr-lab/docs/blob/main/PowerShell/01000_Nutzung/01004_Nutzung.md) · [Releases](https://github.com/pkr-lab/docs/blob/main/PowerShell/03000_Releases/03001_Releases.md)
