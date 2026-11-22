# KielMail

Ein einfacher Mailclient für Linux in Tcl/Tk. KielMail bündelt vorhandene
Werkzeuge (isync, msmtp, mblaze, notmuch, khard, vdirsyncer, w3m,
secret-tool, gpg) unter einer Oberfläche, statt sie nachzubauen.

## Was KielMail kann

- **Lesen:** Unterhaltungen als Karten, Zitate zum Aufklappen, klickbare
  Links, Text markieren und kopieren. Fremde Inhalte werden nicht nachgeladen.
- **Schreiben:** eigener Editor, auf Wunsch ein externer, Antworten,
  Weiterleiten, Anhänge, Entwürfe und Vorlagen.
- **Ordnen:** Archiv nach Jahren, Verschieben, Stern, Mehrfachauswahl mit
  `Strg+Klick` und `Umschalt+Klick`.
- **Suchen:** in allen Ordnern eines Kontos, mit notmuch.
- **Kontakte:** Adressen vervollständigen mit `Tab`, aus gesammelten Adressen
  und aus einem CardDAV-Adressbuch.
- **GnuPG:** Signaturen prüfen, entschlüsseln, signieren und verschlüsseln
  (PGP/MIME).
- **Speicher:** farbiger Punkt vor dem Kontonamen zeigt die Belegung des
  Postfachs, die genauen Werte stehen im Tooltip.
- **Bedienung:** vollständig per Tastatur wie bei Mutt (Übersicht mit `?`),
  heller und dunkler Modus, Deutsch und Englisch.

Nicht enthalten sind OAuth2 (Gmail, Microsoft-Konten), S/MIME und Drucken.
Zum Drucken lässt sich eine Mail im Browser öffnen.

## Starten

KielMail läuft direkt aus dem Repo:

```bash
./kielmail.tcl
```

Voraussetzung: Tcl/Tk 8.6 (Debian: `tcl tk`, Arch: `tcl tk`).

## Im Anwendungsmenü

Dieser Befehl trägt KielMail ins Anwendungsmenü ein, ohne Terminal:

```bash
sh tools/install-desktop.sh
```

Er schreibt `~/.local/share/applications/kielmail.desktop` mit dem Pfad
dieses Ordners und sichert einen vorhandenen Eintrag als `.bak`. Wird der
Ordner verschoben, den Befehl einfach noch einmal ausführen.

Der Eintrag meldet KielMail auch als Programm für `mailto:`-Links an. Zum
Standard wird es erst über den Knopf unter Bearbeiten → Einstellungen.
Wer KielMail schon vor Version 0.14.0 eingetragen hat, führt den Befehl
dafür einmal neu aus.

## Abhängigkeiten

Beim Start prüft KielMail, welche Programme vorhanden sind.
Hilfe → Systemprüfung zeigt jederzeit den Stand.

| Programm      | Debian            | Arch / Artix       | Fehlt es …                                   |
|---------------|-------------------|--------------------|----------------------------------------------|
| `mbsync`      | `isync`           | `isync`            | **Pflicht**, KielMail startet nicht          |
| `msmtp`       | `msmtp`           | `msmtp`            | **Pflicht**                                  |
| mblaze        | `mblaze`          | `mblaze` (AUR)     | **Pflicht**                                  |
| `secret-tool` | `libsecret-tools` | `libsecret`        | **Pflicht**                                  |
| `notmuch`     | `notmuch`         | `notmuch-runtime`  | keine Suche                                  |
| `khard`       | `khard`           | `khard`            | keine CardDAV-Kontakte                       |
| `vdirsyncer`  | `vdirsyncer`      | `vdirsyncer`       | keine CardDAV-Kontakte                       |
| `w3m`         | `w3m`             | `w3m`              | reine HTML-Mails nur im Browser              |
| `gpg`         | `gnupg`           | `gnupg`            | kein Signieren und Verschlüsseln             |
| `xdg-open`    | `xdg-utils`       | `xdg-utils`        | kein „Im Browser öffnen“, keine Anhänge öffnen |
| `curl`        | `curl`            | `curl`             | keine Anzeige der Speicherbelegung           |

Paketnamen geprüft am 20.11.2026: Debian 13 (Paketinhalte), Arch
(Dateidatenbank von core/extra, AUR) und Artix (packages.artixlinux.org).
mblaze gibt es für Arch und Artix nur im AUR.

Debian, alles auf einmal:

```bash
sudo apt install isync msmtp mblaze libsecret-tools notmuch khard vdirsyncer w3m gnupg xdg-utils curl
```

Arch / Artix (mblaze zusätzlich aus dem AUR):

```bash
sudo pacman -S isync msmtp libsecret notmuch-runtime khard vdirsyncer w3m gnupg xdg-utils curl
```

## Lizenzen

- KielMail: GNU GPL, Version 2 (`LICENSE`)
- Courier Prime: SIL Open Font License 1.1 (`fonts/OFL.txt`)
- Tabler Icons: MIT (`images/LICENSE-tabler-icons.txt`)
