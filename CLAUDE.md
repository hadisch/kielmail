# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Projekt-Überblick

KielMail ist ein Mail Client in Tcl/Tk (ttk Widgets) für Linux.

Das Hauptprogramm heißt `kielmail.tcl` und bindet alle Module per `source` ein.

**Vor Änderungen an Oberfläche oder Verhalten `DESIGN.md` lesen. Sie ist verbindlich.**
Weicht eine Aufgabe davon ab, erst nachfragen, dann `DESIGN.md` anpassen, dann programmieren.

## Programm starten

```bash
wish kielmail.tcl
# oder direkt (Shebang: #!/usr/bin/env wish)
./kielmail.tcl
```

## Architektur

### Modulstruktur

`kielmail.tcl` ist das Einstiegspunkt-Skript. Es lädt per `source` alle Module nach. Jede `source`-Anweisung muss einen erklärenden Kommentar, in Englischer Sprache haben. Neue logisch zusammenhängende Codeblöcke gehören in eigene Dateien, nicht direkt in `kielmail.tcl`.

##### Coding-Regeln

- Inline-Kommentare für jede nicht-triviale Zeile; Block-Kommentare für jeden logischen Abschnitt. Ebenfalls in Englisch.
- Neue logisch zusammenhängende Module auslagern, nicht in `kielmail.tcl` schreiben.
- Zielversion ist Tcl/Tk **8.6**. Keine Befehle oder Optionen, die erst ab Tk 9 existieren.
- Alle Quelldateien sind UTF-8. Module immer mit `source -encoding utf-8` laden,
  denn Tcl 8.6 liest Skripte sonst in der Kodierung des Systems.
- **Jeder sichtbare Text steht in `[mc "…"]`**, im Code auf Englisch.
  Das gilt für Beschriftungen, Menüs, Meldungen, Tooltips und Dialoge, ohne Ausnahme.
  Für jeden neuen Text sofort den deutschen Eintrag in `msgs/de.msg` ergänzen.
  Platzhalter (`%s`, `%d`) statt zusammengesetzter Sätze. Details: DESIGN.md, Abschnitt 10.
- Leerzeichen am Zeilenende in Mailtexten und Testdaten **niemals** entfernen
  (Signaturtrenner `-- `, `format=flowed`). Siehe DESIGN.md, Abschnitt 7.

## Versionierung

Versionierungsschema: x.x.x - Die erste Stelle zeigt grundlegende Änderungen an, die zweite Stelle wird bei neu hinzugefügten Features erhöht und die dritte Stelle bei kleineren Anpassungen und Bugfixes. Die Versionsnummer steht in einer Variable in `kielmail.tcl`. Zu jeder Version wird ein Git-Tag gesetzt.

Beim Erhöhen der Versionsnummer:

1. Variable in `kielmail.tcl` anpassen und committen.
2. Tag setzen und alles hochladen:
   ```bash
   git tag vX.Y.Z
   git push origin main --tags   # Forgejo (192.168.178.218)
   ```
