# KielMail

**English** · [Deutsch](#deutsch)

<p>
  <img src="kielmail-light.png" alt="KielMail in light mode / im hellen Modus" width="49%">
  <img src="kielmail-dark.png" alt="KielMail in dark mode / im dunklen Modus" width="49%">
</p>

## English

KielMail is a simple mail client for Linux/BSD written in Tcl/Tk, following
the KISS principle as far as possible.

Website: [kielmail.org](https://kielmail.org/)

Current version: 0.21.1

KielMail does not rebuild what already exists. It bundles proven tools under
one interface: mbsync, msmtp, mblaze, secret-tool, notmuch, khard,
vdirsyncer, w3m, gpg, xdg-open and curl.

### Features

- **Reading:** conversations shown as cards, collapsible quotes, clickable
  links, select and copy text. Remote content is never loaded.
- **Writing:** built-in editor or an external one, reply, forward,
  attachments, drafts and templates. Custom header lines and additional
  sender addresses per account; replies use the address the mail was sent to.
- **Organising:** archive by year, move, star, multiple selection with
  `Ctrl+Click` and `Shift+Click`.
- **Search:** across all folders of an account, using notmuch.
- **Contacts:** address completion with `Tab`, from collected addresses and
  from a CardDAV address book.
- **GnuPG:** verify signatures, decrypt, sign and encrypt (PGP/MIME).
- **Storage:** a coloured dot in front of the account name shows how full the
  mailbox is; the exact values are in the tooltip.
- **Usage:** fully keyboard-driven like Mutt (overview with `?`), light and
  dark mode, German, English, Dutch, Danish, French, Spanish and Italian.

Not included: OAuth2 (Gmail, Microsoft accounts), S/MIME and printing.
To print, open a mail in the browser.

Known limitation: please enter addresses with umlauts or other special
characters in the domain in their `xn--` form, e.g.
`info@xn--mller-kva.example` instead of `info@müller.example`.

### Coexists with existing configurations

KielMail writes the configuration files for the tools itself, into its own
folder `~/.config/kielmail/`. The tools are always called with these files
(e.g. `mbsync -c …`, `msmtp -C …`). Existing configurations such as
`~/.mbsyncrc`, `~/.msmtprc` or those of notmuch, khard and vdirsyncer are
never read or changed. Mail is stored separately under
`~/.local/share/kielmail/` as well. If you already use Mutt, aerc or your own
mbsync setup, KielMail can safely run alongside it.

### Debian package

For Debian 13 and similar systems, each release on Forgejo/GitHub comes
with a package `kielmail_<version>-<revision>_all.deb`. It installs
KielMail to `/usr/share/kielmail/`, the command `kielmail`, the menu entry,
the icon and the font. All programs from “Dependencies” are installed with
it, the optional ones too, so every feature works right away:

```bash
sudo apt install ./kielmail_*_all.deb
```

Then start KielMail from the application menu or with `kielmail`
(`kielmail -m` for the tray). The sections “Running” and “Application
menu” below are only needed when running from the repository. Developers
build the package with `sh tools/build-deb.sh` from the newest tag.

### Running

KielMail runs straight from the repository:

```bash
./kielmail.tcl
```

Requirement: Tcl/Tk 8.6 (Debian: `tcl tk`, Arch: `tcl tk`, FreeBSD: `tcl86 tk86`).

To start KielMail hidden, with only an envelope icon in the system tray, use
`./kielmail.tcl -m` (or `--minimized`). To start it like this whenever you
log in, tick “Start KielMail in the tray when logging in” under
Edit → Preferences. A click on the icon shows the window; closing the window hides it again, and
KielMail keeps fetching mail. A blue dot on the envelope means unread mail in
an inbox. Right-click the icon to quit. This needs tktray (see below).

Help → Check for updates asks GitHub whether there is a newer version and
offers to open its release page. KielMail only does this when you click it.

### Application menu

This command adds KielMail to the application menu, no terminal needed:

```bash
sh tools/install-desktop.sh
```

It writes `~/.local/share/applications/kielmail.desktop` with the path of
this folder and backs up an existing entry as `.bak`. If you move the
folder, simply run the command again.

The entry also registers KielMail as a handler for `mailto:` links. It only
becomes the default via the button under Edit → Preferences. The entry has
included `mailto:` since version 0.14.0. If you created it with an older
version, run the command once more.

`kielmail mailto:…` opens a new message with recipients, subject and text
from the link, also in a KielMail that is already running. Files can be
attached with `kielmail --attach file …`; this is also how `xdg-email` and
Thunar's “Send To → Mail Recipient” work. KielMail shows the full paths and
asks before it attaches anything, because web pages can offer such links, too.
Hidden files (e.g. in `~/.ssh`) are never attached this way.

### Dependencies

On startup KielMail checks which programs are installed.
Help → System check shows the current state at any time.

| Program       | Debian            | Arch / Artix       | FreeBSD             | If missing …                                 |
|---------------|-------------------|--------------------|---------------------|----------------------------------------------|
| `mbsync`      | `isync`           | `isync`            | `isync`             | **required** (1.5+), KielMail does not start |
| `msmtp`       | `msmtp`           | `msmtp`            | `msmtp`             | **required**                                 |
| mblaze        | `mblaze`          | `mblaze` (AUR)     | `mblaze`            | **required**                                 |
| `secret-tool` | `libsecret-tools` | `libsecret`        | `libsecret`         | **required**                                 |
| `notmuch`     | `notmuch`         | `notmuch-runtime`  | `notmuch`           | no search                                    |
| `khard`       | `khard`           | `khard`            | `py312-khard`       | no CardDAV contacts                          |
| `vdirsyncer`  | `vdirsyncer`      | `vdirsyncer`       | `py312-vdirsyncer`  | no CardDAV contacts                          |
| `w3m`         | `w3m`             | `w3m`              | `w3m`               | HTML-only mails only in the browser          |
| `gpg`         | `gnupg`           | `gnupg`            | `gnupg`             | no signing or encryption                     |
| `xdg-open`    | `xdg-utils`       | `xdg-utils`        | `xdg-utils`         | no “Open in browser”, no opening attachments, no check for updates |
| `curl`        | `curl`            | `curl`             | `curl`              | no storage usage display, no check for updates |
| tktray        | `tk-tktray`       | `tktray` (AUR)     | `tktray`            | no tray icon, `-m` shows the window, no start in the tray when logging in |

Package names checked on 2026-11-20: Debian 13 (package contents), Arch
(core/extra file database, AUR) and Artix (packages.artixlinux.org).
On Arch and Artix, mblaze and tktray are only available from the AUR
(tktray checked on 2026-12-02, also for Debian and FreeBSD).
FreeBSD package names checked on 2026-11-28 (freshports.org). For khard and
vdirsyncer the name starts with the Python version (`py312-`), which may change.

Debian, everything at once:

```bash
sudo apt install isync msmtp mblaze libsecret-tools notmuch khard vdirsyncer w3m gnupg xdg-utils curl tk-tktray
```

Arch / Artix (plus mblaze and tktray from the AUR):

```bash
sudo pacman -S isync msmtp libsecret notmuch-runtime khard vdirsyncer w3m gnupg xdg-utils curl
```

FreeBSD:

```bash
sudo pkg install isync msmtp mblaze libsecret notmuch py312-khard py312-vdirsyncer w3m gnupg xdg-utils curl tktray
```

### Reporting bugs

Help → Report a bug shows the versions of KielMail, the most important tools
and your distribution, but no mail addresses, account names or mail contents.
From there you have two ways:

- **GitHub:** “Report on GitHub” opens the
  [issue page](https://github.com/hadisch/kielmail/issues/new?template=bug_report.yml)
  with this information filled in. You need a GitHub account, and the report
  is public.
- **Mail:** “Report by mail” opens a new mail to <info@kielmail.org> with this
  information in the text.

KielMail never sends anything by itself. Reports in German are welcome, too.

### Design specification

The design specification (`DESIGN.md`) is written in German. Comments in
the source code refer to its numbered sections, e.g. "DESIGN.md, section 13".

### Authors

- Hans-Dieter Schlabritz <hadisch@zavb.de>
- Claude (Anthropic): most of the code was written with Claude Code

### Licences

- KielMail: GNU GPL, version 2 (`LICENSE`)
- Courier Prime: SIL Open Font License 1.1 (`fonts/OFL.txt`)
- Tabler Icons: MIT (`images/LICENSE-tabler-icons.txt`)

---

<a id="deutsch"></a>

## Deutsch

[English](#english) · **Deutsch**

KielMail ist ein simpler Mailclient für Linux/BSD in Tcl/Tk, weitestgehend
nach dem KISS-Prinzip.

Website: [kielmail.org](https://kielmail.org/de/)

Aktuelle Version: 0.21.1

KielMail baut nichts nach, was es schon gibt. Es bündelt bewährte Werkzeuge
unter einer Oberfläche: mbsync, msmtp, mblaze, secret-tool, notmuch, khard,
vdirsyncer, w3m, gpg, xdg-open und curl.

### Was KielMail kann

- **Lesen:** Unterhaltungen als Karten, Zitate zum Aufklappen, klickbare
  Links, Text markieren und kopieren. Fremde Inhalte werden nicht nachgeladen.
- **Schreiben:** eigener Editor, auf Wunsch ein externer, Antworten,
  Weiterleiten, Anhänge, Entwürfe und Vorlagen. Eigene Kopfzeilen und weitere
  Absenderadressen je Konto; Antworten gehen von der Adresse, an die die Mail ging.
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
  heller und dunkler Modus, Deutsch, Englisch, Niederländisch, Dänisch, Französisch, Spanisch und Italienisch.

Nicht enthalten sind OAuth2 (Gmail, Microsoft-Konten), S/MIME und Drucken.
Zum Drucken lässt sich eine Mail im Browser öffnen.

Bekannte Einschränkung: Adressen mit Umlauten im Domainteil bitte in der
`xn--`-Schreibweise eingeben, z. B. `info@xn--mller-kva.example` statt
`info@müller.example`.

### Verträgt sich mit vorhandenen Konfigurationen

KielMail erzeugt die Konfigurationsdateien der Werkzeuge selbst, und zwar
in einem eigenen Ordner `~/.config/kielmail/`. Die Werkzeuge werden
ausdrücklich mit diesen Dateien aufgerufen (z. B. `mbsync -c …`,
`msmtp -C …`). Vorhandene Konfigurationen, etwa `~/.mbsyncrc`, `~/.msmtprc`
oder die von notmuch, khard und vdirsyncer, werden nie gelesen oder
verändert. Auch die Mails liegen getrennt unter `~/.local/share/kielmail/`.
Wer schon Mutt, aerc oder ein eigenes mbsync nutzt, kann KielMail also
gefahrlos daneben verwenden.

### Debian-Paket

Für Debian 13 und ähnliche Systeme liegt jedem Release auf Forgejo/GitHub
ein Paket `kielmail_<version>-<revision>_all.deb` bei. Es installiert
KielMail nach `/usr/share/kielmail/`, dazu den Befehl `kielmail`, den
Menüeintrag, das Icon und die Schrift. Alle Programme aus „Abhängigkeiten“
werden mitinstalliert, auch die optionalen, damit gleich alles
funktioniert:

```bash
sudo apt install ./kielmail_*_all.deb
```

Danach startet KielMail über das Anwendungsmenü oder mit `kielmail`
(`kielmail -m` für den Tray). Die Abschnitte „Starten“ und „Im
Anwendungsmenü“ weiter unten braucht man nur, wenn KielMail direkt aus dem
Repo läuft. Entwickler bauen das Paket mit `sh tools/build-deb.sh` aus dem
neuesten Tag.

### Starten

KielMail läuft direkt aus dem Repo:

```bash
./kielmail.tcl
```

Voraussetzung: Tcl/Tk 8.6 (Debian: `tcl tk`, Arch: `tcl tk`, FreeBSD: `tcl86 tk86`).

Mit `./kielmail.tcl -m` (oder `--minimized`) startet KielMail unsichtbar, nur
mit einem Briefumschlag im Tray. Damit das bei jeder Anmeldung passiert, unter
Bearbeiten → Einstellungen „KielMail beim Anmelden im Tray starten“ ankreuzen.
Ein Klick auf das Symbol zeigt das Fenster; Schließen versteckt es wieder, und
KielMail ruft weiter Mails ab. Ein blauer Punkt auf dem Umschlag bedeutet
ungelesene Mails in einem Posteingang. Beenden per Rechtsklick auf das Symbol.
Dafür wird tktray gebraucht (siehe unten).

Hilfe → Nach Updates suchen fragt bei GitHub nach einer neueren Version und
bietet an, ihre Release-Seite zu öffnen. KielMail tut das nur auf Klick.

### Im Anwendungsmenü

Dieser Befehl trägt KielMail ins Anwendungsmenü ein, ohne Terminal:

```bash
sh tools/install-desktop.sh
```

Er schreibt `~/.local/share/applications/kielmail.desktop` mit dem Pfad
dieses Ordners und sichert einen vorhandenen Eintrag als `.bak`. Wird der
Ordner verschoben, den Befehl einfach noch einmal ausführen.

Der Eintrag meldet KielMail auch als Programm für `mailto:`-Links an. Zum
Standard wird es erst über den Knopf unter Bearbeiten → Einstellungen.
Seit Version 0.14.0 meldet der Eintrag auch `mailto:` an. Wer ihn mit einer
älteren Version angelegt hat, führt den Befehl einmal neu aus.

`kielmail mailto:…` öffnet eine neue Mail mit Empfängern, Betreff und Text aus
dem Link, auch in einem schon laufenden KielMail. Dateien hängt
`kielmail --attach Datei …` an; so arbeiten auch `xdg-email` und Thunars
„Senden an → E-Mail-Empfänger“. KielMail zeigt die vollen Pfade und fragt,
bevor es etwas anhängt, denn auch Webseiten können solche Links anbieten.
Versteckte Dateien (z. B. in `~/.ssh`) werden auf diesem Weg nie angehängt.

### Abhängigkeiten

Beim Start prüft KielMail, welche Programme vorhanden sind.
Hilfe → Systemprüfung zeigt jederzeit den Stand.

| Programm      | Debian            | Arch / Artix       | FreeBSD             | Fehlt es …                                     |
|---------------|-------------------|--------------------|---------------------|------------------------------------------------|
| `mbsync`      | `isync`           | `isync`            | `isync`             | **Pflicht** (ab 1.5), KielMail startet nicht   |
| `msmtp`       | `msmtp`           | `msmtp`            | `msmtp`             | **Pflicht**                                    |
| mblaze        | `mblaze`          | `mblaze` (AUR)     | `mblaze`            | **Pflicht**                                    |
| `secret-tool` | `libsecret-tools` | `libsecret`        | `libsecret`         | **Pflicht**                                    |
| `notmuch`     | `notmuch`         | `notmuch-runtime`  | `notmuch`           | keine Suche                                    |
| `khard`       | `khard`           | `khard`            | `py312-khard`       | keine CardDAV-Kontakte                         |
| `vdirsyncer`  | `vdirsyncer`      | `vdirsyncer`       | `py312-vdirsyncer`  | keine CardDAV-Kontakte                         |
| `w3m`         | `w3m`             | `w3m`              | `w3m`               | reine HTML-Mails nur im Browser                |
| `gpg`         | `gnupg`           | `gnupg`            | `gnupg`             | kein Signieren und Verschlüsseln               |
| `xdg-open`    | `xdg-utils`       | `xdg-utils`        | `xdg-utils`         | kein „Im Browser öffnen“, keine Anhänge öffnen, keine Suche nach Updates |
| `curl`        | `curl`            | `curl`             | `curl`              | keine Anzeige der Speicherbelegung, keine Suche nach Updates |
| tktray        | `tk-tktray`       | `tktray` (AUR)     | `tktray`            | kein Tray-Symbol, `-m` zeigt das Fenster, kein Start im Tray beim Anmelden |

Paketnamen geprüft am 20.11.2026: Debian 13 (Paketinhalte), Arch
(Dateidatenbank von core/extra, AUR) und Artix (packages.artixlinux.org).
mblaze und tktray gibt es für Arch und Artix nur im AUR
(tktray geprüft am 02.12.2026, auch für Debian und FreeBSD).
FreeBSD-Paketnamen geprüft am 28.11.2026 (freshports.org). Bei khard und
vdirsyncer steht vorn die Python-Version (`py312-`), sie kann sich ändern.

Debian, alles auf einmal:

```bash
sudo apt install isync msmtp mblaze libsecret-tools notmuch khard vdirsyncer w3m gnupg xdg-utils curl tk-tktray
```

Arch / Artix (mblaze und tktray zusätzlich aus dem AUR):

```bash
sudo pacman -S isync msmtp libsecret notmuch-runtime khard vdirsyncer w3m gnupg xdg-utils curl
```

FreeBSD:

```bash
sudo pkg install isync msmtp mblaze libsecret notmuch py312-khard py312-vdirsyncer w3m gnupg xdg-utils curl tktray
```

### Fehler melden

Hilfe → Fehler melden zeigt die Versionen von KielMail und den wichtigsten
Werkzeugen sowie die Distribution, aber keine Mailadressen, Kontonamen oder
Mailinhalte. Von dort gibt es zwei Wege:

- **GitHub:** „Auf GitHub melden“ öffnet die
  [Issue-Seite](https://github.com/hadisch/kielmail/issues/new?template=bug_report.yml),
  diese Angaben sind schon eingetragen. Dafür ist ein GitHub-Konto nötig, und
  die Meldung ist öffentlich.
- **Mail:** „Per Mail melden“ öffnet eine neue Mail an <info@kielmail.org> mit
  diesen Angaben im Text.

KielMail sendet nie etwas von selbst. Meldungen auf Deutsch sind willkommen.

### Autoren

- Hans-Dieter Schlabritz <hadisch@zavb.de>
- Claude (Anthropic): Der Großteil des Codes entstand mit Claude Code

### Lizenzen

- KielMail: GNU GPL, Version 2 (`LICENSE`)
- Courier Prime: SIL Open Font License 1.1 (`fonts/OFL.txt`)
- Tabler Icons: MIT (`images/LICENSE-tabler-icons.txt`)
