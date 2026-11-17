# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Projekt-Überblick

KielMail ist ein in  Mail Client in Tcl/Tk (ttk Widgets) für Linux.

Das Hauptprogramm heißt `kielmail.tcl` und bindet alle Module per `source` ein.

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

## Versionierung

Versionierungsschema: x.x.x - Die erste Stelle zeigt grundlegende Änderungen an, die zweite Stelle wird bei neu hinzugefügten Features erhöht und die dritte Stelle bei kleineren Anpassungen und Bugfixes.

Beim Erhöhen der Versionsnummer:

1. ```bash
   git push origin main   # Forgejo (192.168.178.218)
   ```
