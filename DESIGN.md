# KielMail – Designentscheidungen

Dieses Dokument hält fest, **was** entschieden wurde und **warum**.
Es ist die Grundlage für die Umsetzung. Wer etwas davon ändern will,
ändert zuerst dieses Dokument.

Stand: 18.11.2026

---

## 1. Grundsätze

- **KISS.** Das Rad wird nicht neu erfunden. KielMail bündelt vorhandene
  Werkzeuge unter einer Oberfläche, statt sie nachzubauen.
- **Vorbild Geary.** Aufbau und Bedienung orientieren sich an Geary,
  ergänzt um das, was Geary fehlt (vor allem GnuPG).
- **Lesbarer Code.** Der Code soll für einen Hobby-Programmierer
  nachvollziehbar bleiben. Einfache Lösungen gehen vor eleganten.

## 2. Technische Basis

| Bereich            | Entscheidung                                   |
|--------------------|------------------------------------------------|
| Sprache            | Tcl/Tk **8.6** mit ttk-Widgets                 |
| Mails abholen      | isync (`mbsync`) → lokale Maildir-Ordner       |
| Mails senden       | msmtp                                          |
| Kontakte           | vdirsyncer → lokale vCards                     |
| HTML → Text        | `w3m -dump`                                    |
| Passwörter         | Schlüsselbund über `secret-tool`               |
| Verschlüsselung    | GnuPG (`gpg`), **optional**                    |
| Übersetzungen      | `msgcat` (in Tcl enthalten)                    |
| Adresssuche        | `khard` (durchsucht die vCards von vdirsyncer) |

**Warum Tk 8.6 und nicht 9:** 8.6 ist fast überall der Standard. Tk 9
bringt zwar eingebaute SVG-Unterstützung, ist aber bei den meisten
Distributionen nur optional oder gar nicht verfügbar.

**GnuPG ist optional:** KielMail muss ohne `gpg` voll funktionieren.
Abzeichen und Menüpunkte für Signieren und Verschlüsseln erscheinen
nur, wenn `gpg` installiert ist. Eine signierte Mail wird ohne `gpg`
ganz normal angezeigt, nur ohne Prüfung.

**Zeichenkodierung:** Tcl 8.6 liest Skriptdateien in der Kodierung des
Systems. Alle Module werden deshalb ausdrücklich mit
`source -encoding utf-8` geladen. Alle Quelldateien sind UTF-8.

## 3. Fensteraufbau

Von oben nach unten:

1. **Menüleiste** (klassisch, Tk-`menu`). Inhalt: siehe Abschnitt 11.
2. **Werkzeugleiste**, aufgeteilt passend zu den drei Spalten:
   - ganz links das **Logo**, danach „Verfassen“
   - über der Liste: Suchfeld
   - über der Unterhaltung: Antworten, Allen antworten, Weiterleiten,
     rechts Archivieren und Löschen
   - ganz rechts der **Schalter Hell/Dunkel**
3. **Drei Spalten** (`ttk::panedwindow`, Breiten verstellbar):
   - links: Konten und Ordner
   - Mitte: Liste der Unterhaltungen (Absender, Betreff, Textanfang, Datum)
   - rechts: Kartenansicht der gewählten Unterhaltung

Ein eigenes Band nur für Logo und Schalter gibt es bewusst **nicht**:
Bei Mail ist die Höhe wertvoll für Liste und Lesebereich.

## 4. Kartenansicht (rechte Spalte)

### Verhalten (wie Geary)

- Älteste Mail oben, neueste unten.
- Aufgeklappt sind nur ungelesene Mails und die neueste Mail.
  Alle anderen sind auf **eine Zeile** zusammengeklappt:
  Absender, Textanfang, Datum.
- Ein Klick auf eine Karte klappt sie auf oder zu.
- Jede aufgeklappte Karte hat eigene Knöpfe: Antworten, Allen antworten,
  Weiterleiten, Mehr. So kann auf jede Mail im Verlauf geantwortet werden.
- Zitierter Text wird zu einer Zeile eingeklappt
  („Zitierten Text anzeigen (n Zeilen)“).

### Kopf einer aufgeklappten Karte

- Absender mit Adresse, Empfänger, Kopie, Datum
- Zeile mit Abzeichen:
  - GnuPG: „Signatur gültig“ / „Signatur ungültig“ / „verschlüsselt“
  - Anhänge mit Dateiname und Größe

### Umsetzung

Die ganze Ansicht ist **ein einziges `text`-Widget**:

- Jede Karte ist ein Bereich mit eigenem Tag (Hintergrund, Einzug, Abstand).
- Knöpfe werden mit `window create` eingebettet.
- Zuklappen über die Tag-Option `-elide`.
- Rollen, Suchen, Markieren und Kopieren funktionieren dadurch von selbst.

Folge: Karten haben eckige Ecken und keine Schatten. Sie heben sich nur
durch Hintergrundfarbe und Abstand ab. Das ist so gewollt.

Verworfen: ein Rahmen pro Karte in einem scrollbaren Canvas
(in Tk deutlich aufwendiger und fehleranfälliger).

## 5. Darstellung von Mails

- Hat eine Mail einen Textteil, wird **der Textteil** angezeigt.
- Reine HTML-Mails werden mit `w3m -dump` in Text umgewandelt.
- Knopf **„Im Browser öffnen“** zeigt bei Bedarf das HTML-Original.
- Bilder von fremden Servern werden nie nachgeladen.
- Mails mit `format=flowed` (RFC 3676) werden zu Absätzen
  zusammengefügt, die sich der Spaltenbreite anpassen.

Bewusst in Kauf genommen: Newsletter und Shop-Mails sehen als Text
schlichter aus als in einem Browser.

## 6. Schrift im Mailtext

- Standard: **Courier Prime, 12 Punkt** (nichtproportional, Schreibmaschine).
- Rückfallebene, falls nicht installiert: IBM Plex Mono, danach
  `TkFixedFont`.
- Nichtproportional, damit Tabellen, Programmausgaben und Signaturen
  so dastehen, wie der Absender sie getippt hat.
- Courier Prime steht unter der SIL OFL 1.1 und darf im Repo
  mitgeliefert werden.
- Getestet mit `schrifttest.tcl` (hell und dunkel).

## 7. Zitate und Signatur

Gilt für das Lesefenster **und** den Editor.

### Zitatebenen

- Die Ebene ergibt sich aus der Zahl der `>` am Zeilenanfang.
  Leerzeichen dazwischen zählen nicht: `>>` und `> >` sind beide Ebene 2.
- Vier Farben, ab Ebene 5 wiederholen sie sich (Ebene 5 = Farbe 1 usw.).

| Ebene | Farbton | Hell      | Dunkel    |
|-------|---------|-----------|-----------|
| 1     | Blau    | `#1F5FA8` | `#7FB2E8` |
| 2     | Grün    | `#2E7D4F` | `#7CC79A` |
| 3     | Braun   | `#A0522D` | `#E0A070` |
| 4     | Violett | `#7A3E9D` | `#C39BE0` |

### Signatur

- Beginnt mit einer Zeile, die **genau** `-- ` lautet
  (zwei Striche, ein Leerzeichen, RFC 3676).
- Alles ab dieser Zeile bis zum Ende der Mail wird grau dargestellt:
  hell `#8A8A8A`, dunkel `#8C8C8C`.
- `--` ohne Leerzeichen wird bewusst **nicht** erkannt, sonst würde
  gelegentlich normaler Text grau.
- Grau ist allein für die Signatur reserviert.

> **Achtung, Leerzeichen am Zeilenende:** In Mails haben sie Bedeutung.
> Das Leerzeichen in `-- ` kennzeichnet die Signatur, und bei
> `format=flowed` bedeutet ein Leerzeichen am Zeilenende „Absatz geht
> weiter“. Weder KielMail noch Editoren oder Werkzeuge dürfen solche
> Leerzeichen in Mailtexten oder Testdaten entfernen. Im Tcl-Code wird
> die Zeile deshalb als `"-- \n"` erzeugt, nicht als Text in `{…}`.

### Grundfarben Mailtext

|          | Hell      | Dunkel    |
|----------|-----------|-----------|
| Grund    | `#FBFAF7` | `#242424` |
| Text     | `#1E1E1E` | `#E4E4E4` |

### Umsetzung

- Lesefenster: Farben werden beim Anzeigen einmal als Tags gesetzt.
  Eingeklappte Zitate erscheinen beim Aufklappen farbig.
- Editor: Nach jeder Änderung (auch Einfügen aus der Zwischenablage)
  wird der **ganze** Text neu eingefärbt. Bei der Größe von Mails ist
  das schnell genug; ein Verfahren nur für geänderte Zeilen wäre
  unnötig kompliziert.
- Die Zeichen `>` bleiben sichtbar. Die Ebene ist also nicht allein
  an der Farbe erkennbar.

## 8. Schreiben von Mails

- Jede neue Mail und jede Antwort öffnet ein **eigenes Fenster**.
  Mehrere Entwürfe können gleichzeitig offen sein.
- Menüpunkt **„Im externen Editor bearbeiten“**: übergibt den Text an
  einen externen Editor (z. B. Micro im Terminal) und holt ihn danach
  zurück.

Verworfen: Antwortfeld unten in der Unterhaltung wie bei Geary
(in Tk fummelig, nur eine Antwort gleichzeitig möglich).

### Aufbau des Fensters

Von oben nach unten:

1. **Werkzeugleiste:** Senden, Anhang, Entwurf speichern; rechts
   Signieren und Verschlüsseln (Umschaltknöpfe, nur wenn `gpg`
   installiert ist) und „Im externen Editor bearbeiten“.
2. **Kopffelder:**
   - Von: Auswahlliste der Konten. Bei Antworten ist das Konto
     vorgewählt, auf dem die beantwortete Mail eingegangen ist.
   - An, Kopie: mit Adressvervollständigung (Abschnitt 14).
   - Blindkopie: normalerweise ausgeblendet, bei Bedarf einblendbar.
   - Betreff.
   - Anhänge: Zeile nur sichtbar, wenn es Anhänge gibt; jeder Anhang
     mit Name, Größe und Knopf zum Entfernen. Hinzufügen über Knopf und
     Dateidialog (Ziehen und Ablegen kann Tk 8.6 nicht ohne Erweiterung).
3. **Textfeld:** Courier Prime, Zitatfarben und graue Signatur wie im
   Lesefenster (Abschnitte 6 und 7), Einfärbung während des Tippens.

### Antworten

- **Standard: Antwort unter dem Zitat** (wie bei Mutt). Der Cursor
  steht beim Öffnen unter dem Zitat. Unnötige Teile des Zitats
  entfernt der Nutzer selbst.
- **Einstellung: Antwort über dem Zitat** (wie bei Outlook und den
  meisten Webmailern). Die Signatur steht dann über dem Zitat.
- Einleitungszeile über dem Zitat: „Am <Datum> schrieb <Name>:“
  (übersetzbar über `msgcat`).

### Signatur

- Wird beim Öffnen des Fensters aus den Kontoeinstellungen eingefügt,
  mit Trennzeile `-- `. Beim Wechsel des Kontos unter „Von“ wird sie
  ausgetauscht.
- Beim Senden prüft KielMail, ob die Trennzeile vor der Signatur genau
  `-- ` lautet, und korrigiert sie notfalls.

### Verschlüsseln

- Nur möglich, wenn für **alle** Empfänger ein öffentlicher Schlüssel
  vorhanden ist. Fehlt einer, nennt KielMail vor dem Senden die
  betroffenen Empfänger und sendet nicht.

### Entwürfe und gesendete Mails

- Entwürfe werden jede Minute automatisch im Entwürfe-Ordner gesichert.
- msmtp verschickt nur. Die Kopie im Gesendet-Ordner legt KielMail
  selbst im lokalen Maildir an; mbsync lädt sie beim nächsten Abruf
  auf den Server.
- Nach dem Senden werden die Empfänger gesammelt (Abschnitt 14).

### Format ausgehender Mails

- **Nur Text. KielMail kann keine HTML-Mails verfassen**, auch nicht
  als Option. Das ist eine Grundsatzentscheidung, keine Lücke.
- Im Textfeld wird ohne feste Zeilenumbrüche geschrieben; das Feld
  bricht nur in der Anzeige um.
- Beim Senden wandelt KielMail den Text in **`format=flowed`**
  (RFC 3676) um:
  - Umbruch bei etwa 72 Zeichen, weiche Umbrüche enden mit einem
    Leerzeichen.
  - Zitierte Zeilen und die Signatur werden **nicht** neu umbrochen
    (Tabellen und ASCII-Kunst bleiben heil).
- Kopfzeile: `Content-Type: text/plain; charset=utf-8; format=flowed`.
- Die Transferkodierung muss Leerzeichen am Zeilenende sicher erhalten
  (z. B. `quoted-printable`). Siehe Abschnitt 7, Warnhinweis.
- Betreff und Namen mit Nicht-ASCII-Zeichen werden nach RFC 2047
  kodiert.

## 9. Logo und Farbmodus

- Logo: Bark (angelehnt an die Gorch Fock), eigene Zeichnung.
  - Vorlage: `kielmail-logo-hell.svg`, `kielmail-logo-dunkel.svg`
  - Im Programm: PNG-Dateien, da Tk 8.6 kein SVG kann
    - `-28.png` für die Werkzeugleiste
    - `-64.png` für Fenstersymbol und „Über KielMail“
  - Neu erzeugen: `logo-erzeugen.py`, danach `rsvg-convert`
- Hell/Dunkel wird zur Laufzeit umgeschaltet und gespeichert.
  Beim Umschalten wird auch das Logo getauscht.

## 10. Mehrsprachigkeit

KielMail soll auch außerhalb Deutschlands nutzbar sein. Deshalb ist
es von Anfang an mehrsprachig angelegt; nachträglich wäre der Umbau
aufwendig.

- Werkzeug: `msgcat`, Bestandteil von Tcl, keine zusätzliche Abhängigkeit.
- **Originalsprache im Code ist Englisch.** Jeder sichtbare Text steht
  in `[mc "…"]`. Deutsch und weitere Sprachen kommen als Dateien dazu.
- Übersetzungen liegen im Ordner `msgs/`, eine Datei pro Sprache
  (`de.msg`, später z. B. `nl.msg`), Kodierung UTF-8.
- Die Sprache wird automatisch aus `LANG` ermittelt. In den
  Einstellungen kann sie überschrieben werden.
- Fehlt eine Übersetzung, erscheint der englische Text. Das Programm
  läuft trotzdem.
- Datumsangaben werden mit `clock format … -locale` passend zur
  Sprache formatiert.
- Eine neue Sprache erfordert keine Änderung am Code, nur eine neue
  `.msg`-Datei. Übersetzer brauchen keine Tcl-Kenntnisse.

### Regeln für Texte

- Platzhalter statt zusammengesetzter Sätze:
  `[mc "%d of %d messages" $n $total]`, nicht
  `"[mc messages]: $n"`. Satzbau unterscheidet sich je nach Sprache.
- `msgcat` kennt **keine Pluralformen**. Texte so formulieren, dass
  eine Form passt (z. B. „Ungelesen: 5“), oder getrennte Einträge für
  Einzahl und Mehrzahl verwenden.
- Unterstrichene Buchstaben in Menüs (`-underline`) werden aus der
  Übersetzung abgeleitet (Markierung mit `&`, z. B. `"&File"` →
  `"&Datei"`), nicht als feste Zahl im Code.
- Meldungen externer Werkzeuge (`gpg`, `mbsync`, `msmtp`, `w3m`)
  werden nicht übersetzt; sie erscheinen so, wie das Werkzeug sie liefert.

## 11. Menüs

Grundsatz: alles Nötige, nichts darüber hinaus. Angegeben ist der
deutsche Text, in Klammern der englische Originaltext im Code.

**Datei** (File)
- Neue Nachricht (New message) – `Strg+N`
- Mails abrufen (Get mail) – `F5`, startet `mbsync`
- Nachricht speichern unter … (Save message as …) – als `.eml`
- Anhänge speichern … (Save attachments …)
- Beenden (Quit) – `Strg+Q`

**Bearbeiten** (Edit)
- Rückgängig, Ausschneiden, Kopieren, Einfügen, Alles markieren
  (Undo, Cut, Copy, Paste, Select all) – übliche Kürzel
- In Nachricht suchen (Find in message) – `Strg+F`
- Einstellungen … (Preferences …) – `Strg+,`

**Ansicht** (View)
- Hell / Dunkel (Light / dark) – `Strg+D`
- Schrift größer / kleiner (Larger / smaller text) – `Strg++` / `Strg+-`
- Alle Nachrichten aufklappen / zuklappen (Expand / collapse all)
- Zitate immer anzeigen (Always show quotes) – Häkchen
- Alle Kopfzeilen anzeigen (Show all headers)
- Quelltext anzeigen (Show source) – `Strg+U`
- Im Browser öffnen (Open in browser)

**Nachricht** (Message)
- Antworten (Reply) – `Strg+R`
- Allen antworten (Reply all) – `Strg+Umschalt+R`
- Weiterleiten (Forward) – `Strg+L`
- Als gelesen / ungelesen markieren (Mark as read / unread)
- Mit Stern markieren (Star)
- Verschieben nach … (Move to …)
- Archivieren (Archive)
- Löschen (Delete) – `Entf`

**Konten** (Accounts)
- Konten bearbeiten … (Edit accounts …)
- Kontakte abgleichen (Sync contacts) – startet `vdirsyncer sync`

**Hilfe** (Help)
- Tastenkürzel (Keyboard shortcuts)
- Über KielMail (About KielMail)

**Bewusst weggelassen: Drucken.** Tk 8.6 hat keine Druckfunktion.
„Im Browser öffnen“ deckt das ab (Drucken und PDF über den Browser).

## 12. Konten und Konfiguration

KielMail richtet isync und msmtp selbst über die Einstellungen ein.
Für Nutzer ohne Erfahrung mit diesen Werkzeugen wäre alles andere
abschreckend. Damit KISS dabei nicht verloren geht:

- **Eigene Dateien, fremde bleiben unberührt.** KielMail erzeugt
  `~/.config/kielmail/mbsyncrc` und `~/.config/kielmail/msmtprc` und
  ruft die Werkzeuge mit `mbsync -c …` und `msmtp -C …` auf.
  Vorhandene `~/.mbsyncrc` oder msmtp-Konfigurationen (z. B. für Mutt)
  werden nie gelesen oder verändert.
- **Eine Quelle der Wahrheit.** Die Kontodaten speichert KielMail in
  seiner eigenen Einstellungsdatei. Die Konfigurationsdateien der
  Werkzeuge werden daraus bei jeder Änderung **komplett neu erzeugt**
  und tragen im Kopf den Hinweis „Automatisch erzeugt, nicht von Hand
  bearbeiten“. Es wird nichts eingelesen und gezielt geändert.
- **Keine Passwörter im Klartext.** Weder in der Einstellungsdatei noch
  in den erzeugten Dateien. Die Werkzeuge holen das Passwort per Befehl
  (`PassCmd` bei mbsync, `passwordeval` bei msmtp).
- **Passwörter liegen im Schlüsselbund des Desktops** (Secret Service,
  z. B. gnome-keyring, KeePassXC, KWallet). Zugriff über `secret-tool`
  (Paket `libsecret` bzw. `libsecret-tools`):
  - Speichern beim Anlegen des Kontos:
    `secret-tool store --label="KielMail: <adresse>" service kielmail account <adresse>`
  - Abruf in den erzeugten Dateien:
    `secret-tool lookup service kielmail account <adresse>`
  - Findet KielMail keinen Schlüsselbund, zeigt es einen klaren Hinweis,
    was fehlt und wie man es einrichtet. Es gibt **keine** Ausweichlösung
    (keine Klartextdatei, keine zweite Variante mit GnuPG).
- **Kein OAuth2.** Gmail und Microsoft-Konten werden vorerst nicht
  unterstützt, da sie OAuth2 verlangen (Browser-Anmeldung,
  Token-Erneuerung, Registrierung beim Anbieter). Anbieter mit
  Passwort-Anmeldung (z. B. united-domains, Posteo, mailbox.org,
  GMX, Web.de) werden unterstützt.

## 13. Dialog „Konten bearbeiten“

Aufruf: Menü Konten → Konten bearbeiten …

### Aufbau

- Links die **Liste der Konten** (Kontoname, darunter die Adresse),
  darunter Knöpfe `+` (hinzufügen) und `−` (entfernen, mit Rückfrage).
- Rechts die Einstellungen des gewählten Kontos in sechs Reitern
  (`ttk::notebook`).
- Unten: „Verbindung prüfen“ links, „Abbrechen“ und „Speichern“ rechts.

### Reiter

| Reiter    | Inhalt |
|-----------|--------|
| Allgemein | Kontoname, Absendername, E-Mail-Adresse, automatischer Abruf (Intervall in Minuten oder nur von Hand) |
| Server    | IMAP: Server, Port, Sicherheit (SSL/TLS oder STARTTLS), Benutzer. SMTP: dasselbe. Ein gemeinsames Passwort (im Schlüsselbund). Benutzer ist mit der E-Mail-Adresse vorbelegt. |
| Ordner    | Zuordnung der Serverordner zu Gesendet, Entwürfe, Papierkorb, Archiv, Spam. Auswahllisten mit den Ordnern vom Server; KielMail schlägt eine Zuordnung anhand der Namen vor. |
| Signatur  | Textfeld, eine Signatur pro Konto. Den Trenner `-- ` fügt KielMail selbst ein; er steht nicht im Textfeld. |
| GnuPG     | Schlüssel für dieses Konto, „Standardmäßig signieren“. Reiter nur sichtbar, wenn `gpg` installiert ist. |
| Kontakte  | CardDAV-Adresse, Benutzer, Passwort (im Schlüsselbund, vorbelegt mit dem Passwort des Mailkontos), Abgleich-Intervall. Leer = kein CardDAV. Siehe Abschnitt 14. |

### Voreinstellungen für bekannte Anbieter

- Nach Eingabe der E-Mail-Adresse füllt KielMail Server, Ports und
  Sicherheit anhand der Domain aus einer eingebauten Liste aus.
- Die Liste ist eine eigene Datendatei (kein Code), damit sie leicht
  zu pflegen und zu ergänzen ist.
- Erste Einträge: united-domains, Posteo, mailbox.org, GMX, Web.de.
  Die Daten werden den offiziellen Hilfeseiten der Anbieter entnommen.
- Unbekannte Domain: Felder bleiben leer, Eingabe von Hand.
- Vorbelegte Werte bleiben jederzeit änderbar.

### Verbindung prüfen

- IMAP: `mbsync --list` mit einer vorläufigen Konfiguration. Prüft
  Server, Verschlüsselung und Anmeldung und liefert die Ordnerliste
  für den Reiter „Ordner“.
- SMTP: `msmtp --serverinfo` prüft Verbindung und Verschlüsselung,
  vermutlich aber nicht die Anmeldung. Beim Programmieren klären;
  falls nötig, zusätzlicher Knopf „Testmail an mich senden“.
- Fehlermeldungen der Werkzeuge werden im Dialog angezeigt, nicht
  verschluckt.

## 14. Kontakte und Adressvervollständigung

KielMail hat **kein Adressbuch** zum Anzeigen und Bearbeiten. Es gibt
nur eine Vervollständigung bei der Eingabe von Adressen, wie bei Mutt.

### Quellen

1. **CardDAV-Adressbuch** (falls im Reiter „Kontakte“ eingerichtet):
   vdirsyncer gleicht es mit lokalen vCard-Dateien ab. Gesucht wird in
   dieser lokalen Kopie mit `khard email --parsable <suchbegriff>`,
   nicht live auf dem Server (schnell, funktioniert auch offline).
2. **Gesammelte Adressen:** Bei **jedem Versand** trägt KielMail die
   Empfänger aus An und Kopie in eine Textdatei ein
   (`~/.local/share/kielmail/adressen.txt`, eine Zeile `Name <adresse>`),
   sofern sie nicht im CardDAV-Adressbuch stehen. Absender eingehender
   Mails werden **nicht** gesammelt (sonst landet jeder Newsletter darin).
   Das CardDAV-Adressbuch wird von KielMail nie verändert.
   **Erstbefüllung:** Beim ersten Einrichten eines Kontos geht KielMail
   nach dem ersten Abruf einmalig den Gesendet-Ordner durch und übernimmt
   alle Empfänger (An, Kopie) nach denselben Regeln.

### Bedienung

- Teil von Name oder Adresse tippen, dann **Tab**.
- Genau ein Treffer: wird sofort eingesetzt.
- Mehrere Treffer: kleine Liste unter dem Feld, Auswahl mit Pfeiltasten
  und Enter, Escape bricht ab.
- Reihenfolge: zuerst Treffer aus dem Adressbuch, dann gesammelte
  Adressen, jeweils die zuletzt verwendeten zuerst.
- Suche ohne Unterscheidung von Groß- und Kleinschreibung, in Name
  und Adresse.

### Konfiguration

Wie bei isync und msmtp (Abschnitt 12): KielMail erzeugt eigene Dateien
`~/.config/kielmail/vdirsyncer` und `~/.config/kielmail/khard.conf` und
ruft die Werkzeuge mit `vdirsyncer -c …` bzw. `khard -c …` auf.
Das Passwort holt vdirsyncer per Befehl aus dem Schlüsselbund
(`password.fetch = ["command", "secret-tool", "lookup", …]`).
Vorhandene Konfigurationen des Nutzers werden nicht angefasst.

## 15. Tastaturbedienung

Wie bei Mutt. Einzeltasten wirken **nur**, wenn der Fokus in der Liste
der Unterhaltungen oder in der Kartenansicht liegt, nie in Eingabe-
feldern oder im Editor. Die `Strg`-Kürzel aus den Menüs (Abschnitt 11)
gelten zusätzlich überall. Die Belegung soll später leicht änderbar
sein (eine zentrale Tabelle im Code, keine verstreuten `bind`-Befehle).

| Taste            | Funktion                                   |
|------------------|--------------------------------------------|
| `j` / `k`, Pfeile | nächste / vorige Unterhaltung             |
| `Enter`          | Unterhaltung öffnen                        |
| `Leertaste`      | im Lesebereich weiterblättern              |
| `Tab`            | nächste ungelesene Unterhaltung            |
| `c`              | Ordner wechseln                            |
| `m`              | neue Nachricht                             |
| `r`              | antworten                                  |
| `g`              | allen antworten                            |
| `f`              | weiterleiten                               |
| `a`              | **archivieren** (Abschnitt 16)             |
| `s`              | verschieben nach …                         |
| `d`              | löschen (in den Papierkorb)                |
| `N`              | gelesen / ungelesen umschalten             |
| `F`              | Stern setzen / entfernen                   |
| `h`              | alle Kopfzeilen ein / aus                  |
| `/`              | suchen                                     |
| `?`              | Übersicht der Tastenkürzel                 |

Bewusst **nicht** belegt: `q` zum Beenden. In einem Fenster mit
Maus reicht ein versehentlicher Tastendruck sonst, um das Programm zu
schließen. Beenden nur mit `Strg+Q` oder über das Menü.

## 16. Archivieren

Übernommen von Dieters Mutt-Einrichtung (dort Makro auf `A` mit
`imap_archive.py`), in KielMail ohne Hilfsskripte.

- Taste **`a`** oder Menü Nachricht → Archivieren.
- Ziel: **`<Archivordner>.<Jahr>`**, z. B. `INBOX.Archives.2026`.
  Der Archivordner wird im Reiter „Ordner“ des Kontos festgelegt
  (Abschnitt 13); das Trennzeichen (`.` oder `/`) richtet sich nach dem
  Server.
- **Das Jahr kommt aus dem Datum der Mail** (Kopfzeile `Date`), nicht
  aus dem aktuellen Datum. Fehlt die Kopfzeile oder ist sie unlesbar:
  Eingangsdatum der Datei, notfalls das aktuelle Jahr.
- **Fehlt der Jahresordner, legt KielMail ihn ohne Rückfrage an**
  (lokaler Maildir-Ordner mit `cur`, `new`, `tmp`). mbsync legt ihn
  beim nächsten Abruf auf dem Server an. Dafür enthält die erzeugte
  mbsync-Konfiguration `Create Both` und `Expunge Both`.
- Kein Bestätigungsdialog. Die Mail verschwindet sofort aus der Liste.

> **Stolperfalle mbsync:** Dateinamen im Maildir enthalten die UID der
> Mail auf dem Server (`,U=1234`). Beim Verschieben in einen anderen
> Ordner muss dieser Teil aus dem Dateinamen **entfernt** werden, sonst
> gerät der Abgleich durcheinander. Gilt für jedes Verschieben, nicht
> nur fürs Archivieren.

## 17. Offene Punkte

- [x] Inhalt der Menüs (Abschnitt 11)
- [x] Ablage der Passwörter (Abschnitt 12: Schlüsselbund)
- [x] Dialog „Konten bearbeiten“ (Abschnitt 13)
- [x] Kontakte und Adressvervollständigung (Abschnitt 14)
- [x] Tastaturbedienung wie bei Mutt (Abschnitt 15)
- [x] Archivieren in Jahresordner (Abschnitt 16)
- [x] Fenster zum Schreiben (Abschnitt 8)
- [x] Format ausgehender Mails (Abschnitt 8)
- [ ] Linke Spalte: Darstellung mehrerer Konten, Ordnersymbole,
      Zähler für ungelesene Mails
- [ ] Mittlere Spalte: Markierungen (ungelesen, Stern, Anhang),
      Gruppierung zu Unterhaltungen. Dabei klären: Archiviert `a` in der
      Liste die ganze Unterhaltung oder nur eine Mail?
- [ ] Schalter Hell/Dunkel: ttk hat kein Schalter-Widget, eigene Lösung nötig
- [ ] ttk-Theme und Farbpalette für hell und dunkel
- [ ] Suche (Umfang, Werkzeug)
- [ ] Ordnerstruktur im Repo (z. B. `bilder/`, `schriften/`)
