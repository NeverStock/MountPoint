# MountPoint 1.3.0 — Benutzerhandbuch

**Deutsch** / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint öffnet jeweils ein Volume. Beginne mit einem vertrauten Laufwerk und sichere wichtige Dateien.

## Installation

Du brauchst einen Mac mit Apple Chip und macOS 26 oder neuer, [Homebrew](https://brew.sh/) und die Apple Command Line Tools. Halte mehrere GB frei und führe diese Befehle im Terminal aus.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Schließe die Installation mit dem vorgesehenen Benutzerkonto ab. Rufe `mountpoint-setup path` auf und sichere beide Pakete außerhalb von Homebrew. Zum Entfernen brauchst du das passende Paket derselben Build-Version.

> Homebrew erstellt die Pakete lokal. Sie haben weder eine Developer-ID-Signatur noch eine Beglaubigung durch Apple.

## Erster Start

1. Öffne MountPoint im Ordner „Programme“. Über das Symbol in der Menüleiste kannst du mit **MountPoint einrichten** die Einrichtung wiederholen.
2. Aktiviere fuse-t unter „Anmeldeobjekte & Erweiterungen“ → „Dateisystemerweiterungen“ und prüfe die Verbindung erneut.
3. Falls sich FUSE-T öffnet, warte den Start ab. Wähle nur den Ordner `s` in `6DY7Z4SVDZ.org.fuset.fskit-srv`. Fehlt er, behalte Namen und Speicherort bei und klicke auf **Erstellen**.
4. Wähle **Jedes Mal fragen** für eine Bestätigung pro Sitzung oder **Dienst aktivieren** für den Zugriff ohne wiederholte Passwortabfrage. Erlaube für den Dienst unter **Anmeldeobjekte** die Hintergrundaktivität von MountPoint und klicke auf **Erneut prüfen**.

> macOS kann das lokale NTFS-Volume als Netzwerkvolume behandeln. Diese Freigabe gilt auch für andere Netzwerkvolumes.

## Arbeiten im Finder

Schließe das Laufwerk an und wähle das Volume. Schließe bei NTFS alle Dateien darauf, klicke auf **Schreibzugriff aktivieren** und bestätige. Warte vor dem Speichern auf **Lesen und Schreiben**. Klicke auf **Im Finder zeigen** oder drücke im Finder ⇧⌘C.

Steht dort bereits **Lesen und Schreiben**, öffne das Volume im Finder unter „Orte“. Kopiere Dateien oder speichere sie aus anderen Apps. macOS öffnet NTFS normalerweise schreibgeschützt.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Beginne mit **Nur Lesen**. Schreibzugriffe sind experimentell. Verwende eine Datenpartition. Btrfs benötigt ein einzelnes Gerät, ZFS einen intakten, unverschlüsselten Pool mit nur einem Dateisystem. LUKS, LVM und Verbundlaufwerke werden nicht unterstützt.

## Automatisch verbinden

Nach der Erstinstallation gilt der manuelle Modus. Für die Automatik müssen die App laufen und der Dienst verfügbar sein. Der Dienst allein aktiviert das Schreiben nicht.

Mit diesen Einstellungen aktivierst du das Schreiben nur für ein vertrautes Volume automatisch. Als Standard gilt **Lesen und Schreiben** auch für neue Laufwerke.

1. **Beim Anschließen** → **Manuell**
2. **Für dieses Volume** → **Lesen und Schreiben** → **Sichern**

**Ausnahmen**

Für diese Volumes gelten eigene Einstellungen. Mit „Standard verwenden“ entfernst du eine Ausnahme. Änderungen gelten ab dem nächsten Anschließen.

Nach dem Schließen des Fensters bleibt MountPoint in der Menüleiste. Mit **MountPoint starten** → **Bei Anmeldung** startet die App im Hintergrund. Über **Sprache** → **Wie in macOS** übernimmst du die Systemsprache.

## Sicher auswerfen

Schließe die Dateien. Klicke im Finder auf ⏏ oder in MountPoint auf **Auswerfen**. Warte auf **Laufwerk kann entfernt werden**. Wirf ein erneut angezeigtes schreibgeschütztes Volume ebenfalls aus. Sind noch Partitionen aktiv, wirf das gesamte Gerät im Festplattendienstprogramm aus.

## Nach Updates suchen

MountPoint sucht täglich auf GitHub nach stabilen Versionen, solange die App läuft. Die Option **Täglich nach Updates suchen** findest du in der Menüleiste. Klicke unten links auf die Version oder wähle **Nach Updates suchen…**. Ein blauer Pfeil weist auf ein Update hin. **Später** blendet den automatischen Hinweis für diese Version aus.

War ein Laufwerk aktiv, wirf es aus und prüfe erneut. Während des Builds pausieren neue Verbindungen. Brichst du vor **Fortfahren** ab, laufen App und Dienst weiter.

> Verweist Homebrew noch auf eine ältere Version, versuche es später erneut. Bewahre vor dem Update das aktuelle Deinstallationspaket auf.

Wirf die Laufwerke aus und wähle **Mit Homebrew aktualisieren**. Nach dem Build hebt **Fortfahren** die Registrierung des Dienstes auf und beendet die App. Schließe die Installation ab, öffne MountPoint erneut und prüfe die Rechte. Fehlt Homebrew oder die Prüfsumme, wähle für die manuelle Installation **Auf GitHub ansehen**.

Für ein Update im Terminal wähle zuerst **Update vorbereiten** in der Menüleiste. Schließe die Installation ab und öffne MountPoint erneut.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Fehler beheben

- Blockiert macOS den Dienst, prüfe den Festplattenvollzugriff nur für `local.mountpoint.sdaccess`. Die App selbst benötigt dieses weitreichende Recht nicht. Für eine Sitzung kannst du, falls verfügbar, **Mit Bestätigung** wählen.
- Nicht beide Treiber erreichen den Dienst. Prüfe das Benutzerkonto und die Hintergrundaktivität. Nach einem Update musst du den Dienst eventuell erneut registrieren.
- Das Volume konnte nicht eingebunden werden. Prüfe in den Systemeinstellungen, ob „fuse-t“ unter „Dateisystemerweiterungen“ aktiviert ist.
- Das Laufwerk ist schreibgeschützt. Prüfe den Lock-Schalter.
- Das Laufwerk wird verwendet. Schließe alle darauf geöffneten Dateien und versuche es erneut.
- Die NTFS-Prüfung ist fehlgeschlagen. Falls Windows im Ruhezustand war, fahre es vollständig herunter. Prüfe das Laufwerk in Windows und wirf es sicher aus.
- Die Verbindung wurde unterbrochen. Der Schreibvorgang wurde möglicherweise nicht abgeschlossen. Prüfe beim nächsten Anschließen die zuletzt gesicherten Dateien.

## MountPoint entfernen

Wirf alle Laufwerke aus und wähle **Entfernung vorbereiten** in der Menüleiste. Führe `mountpoint-setup remove` aus oder öffne das passende Deinstallationspaket. Schließe die Deinstallation ab, bevor du den folgenden Homebrew-Befehl ausführst. Gemeinsam genutzte FUSE-T-Komponenten und Einstellungen bleiben erhalten.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
