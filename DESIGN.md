# KielMail – Designentscheidungen

Dieses Dokument hält fest, **was** entschieden wurde und **warum**.
Es ist die Grundlage für die Umsetzung. Wer etwas davon ändern will,
ändert zuerst dieses Dokument.

Stand: 02.12.2026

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
| Listen, Unterhaltungen | mblaze (`mlist`, `mthread`, `mscan`, `mflag`) |
| Suche              | `notmuch` (nur Suchindex, keine Schlagwörter)  |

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
   Fenstergröße und die Breiten der linken und mittleren Spalte merkt
   sich KielMail beim Beenden und stellt sie beim Start wieder her
   (Abschnitt 12, `[window]`). Nicht gemerkt werden die Position (die
   bestimmt der Fenstermanager, unter Wayland geht es ohnehin nicht)
   und der Zustand „maximiert“.
4. **Statuszeile**, schmal (eine Textzeile): zeigt den Abruf von Mails
   und dessen Fehler (Abschnitt 12, „Mails abrufen“).

Ein eigenes Band nur für Logo und Schalter gibt es bewusst **nicht**:
Bei Mail ist die Höhe wertvoll für Liste und Lesebereich.

## 4. Kartenansicht (rechte Spalte)

### Verhalten (wie Geary)

- **Anzeige sofort bei Auswahl** in der Liste (Klick, `j`/`k`).
  `Enter` oder Doppelklick setzt den Fokus in die Kartenansicht
  (dort blättert die Leertaste).
- **Gelesen beim Anzeigen:** Wird eine Unterhaltung gewählt, werden ihre
  ungelesenen Mails im aktuellen Ordner als gelesen markiert
  (`mflag -S`); Punkt und Zähler verschwinden. `N` schaltet zurück.
  Beim Neuladen derselben Unterhaltung (nach `N`, nach einem Abruf)
  wird nichts markiert, sonst wäre `N` sofort wieder aufgehoben.
- Älteste Mail oben, neueste unten.
- Aufgeklappt sind nur ungelesene Mails und die neueste Mail.
  Alle anderen sind auf **eine Zeile** zusammengeklappt:
  Absender, Textanfang, Datum.
- Ein Klick auf eine Karte klappt sie auf oder zu: auf die zugeklappte
  Zeile bzw. auf die Kopfzeile (Absender, Datum) der aufgeklappten
  Karte. Ein Klick in den Text klappt nicht zu, damit man Text markieren
  und kopieren kann.
- Eine neu gewählte Unterhaltung beginnt oben (Betreff als Titel, dann
  die Karten). Wird dieselbe Unterhaltung neu geladen (gelesen markiert,
  neuer Abruf), bleiben Position und auf-/zugeklappte Karten erhalten.
- Eigene Mails heißen in der zugeklappten Zeile „ich“ (Vergleich mit
  den Adressen aller Konten).
  Es zählt nur die echte Adresse aus der
  Kopfzeile `From`, nie eine Adresse oder `TO:` im angezeigten Namen.
- Jede aufgeklappte Karte hat eigene Knöpfe: Antworten, Allen antworten,
  Weiterleiten, Mehr. So kann auf jede Mail im Verlauf geantwortet werden.
  Sie stehen als kleine Symbolknöpfe (Tooltip statt Text) **rechts in
  der Kopfzeile**, das Datum links daneben. „Mehr“ öffnet ein Menü;
  Einträge, die es noch nicht gibt, sind ausgegraut.
- **Menü „Mehr“** (auch per Rechtsklick auf die Kopfzeile oder die
  zugeklappte Zeile einer Karte): Archivieren, Löschen, Verschieben
  nach …, Als gelesen / ungelesen markieren, Stern setzen / entfernen,
  dann Quelltext, Im Browser öffnen, Speichern unter. Die Aktionen
  betreffen nur diese eine Mail, in dem Ordner, in dem sie liegt (auch
  eine eigene Antwort im Gesendet-Ordner).
- Zitierter Text wird zu einer Zeile eingeklappt
  („Zitierten Text anzeigen (n Zeilen)“), aber nur **zusammenhängende
  Zitatblöcke ab 4 Zeilen**. Kürzere Zitate bleiben sichtbar, damit
  Antworten zwischen den Zeilen lesbar bleiben. Aufgeklappt steht über
  dem Block „Zitierten Text verbergen“.

### Kopf einer aufgeklappten Karte

- Absender mit Adresse, Empfänger, Kopie, Datum
- **Absender** (von Dieter entschieden 17.12.2026): In den Namen kann ein
  Fremder jede beliebige Adresse schreiben, z. B.
  `"Bank <info@bank.de>" <betrug@example.net>`. Deshalb:
  - Adressen im Namen werden weggelassen, hier, in der zugeklappten Zeile und
    in der Liste. Bleibt kein Name übrig, steht dort die echte Adresse.
  - Die echte Adresse wird in der Karte **nie gekürzt**. Passt „Name <Adresse>“
    nicht in die Kopfzeile, steht dort nur der Name (notfalls gekürzt) und die
    Adresse vollständig in einer eigenen Zeile darunter.
  - Steuerzeichen, die die Schreibrichtung umkehren, werden entfernt, in der
    Adresse durch `?` ersetzt.
  - „Alle Kopfzeilen“ und der Quelltext zeigen die Zeile weiterhin unverändert.
- Zeile mit Abzeichen:
  - GnuPG: „Signatur gültig“ / „gültig, Schlüssel nicht bestätigt“ /
    „Signatur ungültig“ / „Schlüssel fehlt“ / „verschlüsselt“
    (siehe „GnuPG beim Lesen“)
  - Anhänge mit Dateiname und Größe

### Quelltext und Speichern

- **Quelltext anzeigen** (`Strg+U`, Menü „Ansicht“, „Mehr“): eigenes,
  nicht blockierendes Fenster mit dem Betreff als Titel; die Rohdaten
  der Mail in nichtproportionaler Schrift, nur lesbar, markier- und
  kopierbar. `Esc` schließt.
- **Nachricht speichern unter …** (Menü „Datei“, „Mehr“): die Mail
  unverändert als `.eml`; Vorschlag für den Namen aus dem Betreff,
  bereinigt wie bei Anhängen; `/` und `\` werden zu `-` („Rechnung 03/2026“
  → `Rechnung 03-2026.eml`).
- Aus den Menüs gilt beides für die neueste Mail der gewählten
  Unterhaltung, aus „Mehr“ für die Mail der Karte.

### Menü „Ansicht“

- **Schrift größer / kleiner** (`Strg++` / `Strg+-`): nur der Mailtext
  (`mailfont`), in 1-Punkt-Schritten von 8 bis 24 Punkt; gemerkt in
  `[general] mail_font_size`.
- **Alle Nachrichten aufklappen / zuklappen**: alle Karten der
  Unterhaltung.
- **Zitate immer anzeigen** (Häkchen): lange Zitate werden nicht
  eingeklappt; gemerkt in `[general] show_quotes`.
- **Alle Kopfzeilen anzeigen** (Häkchen, Taste `h`): statt An und Kopie
  alle Kopfzeilen der Mail (dekodiert, `mhdr -d`); nach dem Start
  wieder aus.

### Anhänge

- **Klick** auf ein Abzeichen öffnet den Anhang mit dem passenden
  Programm (`xdg-open`); **Rechtsklick**: „Öffnen“, „Speichern unter …“.
- **Ausführbare Dateitypen** (z. B. `.desktop`, `.sh`, `.exe`, `.bat`,
  `.jar`, `.py`, `.AppImage`, `.run`, `.deb`) werden **nie geöffnet**,
  nur gespeichert; ein Klick zeigt einen kurzen Hinweis. Das gilt auch für
  Namen, die sich nicht dekodieren lassen (`=?…?=` mit unbekanntem
  Zeichensatz), und für Anhänge ohne lesbaren Namen („Anhang“): Ihr Typ ist
  nicht erkennbar.
- **Datei → Anhänge speichern …** speichert alle Anhänge aller Mails
  der gewählten Unterhaltung in einen gewählten Ordner. Gleiche Namen
  bekommen „ (2)“, „ (3)“ … angehängt; vorhandene Dateien werden nie
  überschrieben.
- **Dateinamen werden bereinigt:** nur der letzte Teil (kein Pfad, kein
  `../`), ohne Steuerzeichen und Zeichen für die Schreibrichtung (mit U+202E
  sähe `gnp.exe` aus wie `exe.png`), ohne führende Punkte oder Leerzeichen;
  eine Tilde am Anfang wird zu `_` (Tcl 8.6 hielte sie für ein Home-Verzeichnis);
  leer bleibt „Anhang“. Lange Namen werden auf 200 Bytes gekürzt, die
  Endung bleibt dabei erhalten.
- **Liste der Teile** (`mshow -t`): Ein Name kann kodierte Zeilenumbrüche
  enthalten und so einen Teil vortäuschen, den es nicht gibt. KielMail prüft
  deshalb, ob die Nummern lückenlos sind und der letzte Teil existiert.
  Stimmt das nicht, liest es jeden Teil einzeln (höchstens 200). Sehr lange
  Namen (kodiert über etwa 500 Bytes) gibt `mshow` leer aus; der Anhang
  erscheint dann als „Anhang“.
- Herausgeschrieben mit `mshow -O <mail> <teil>`. Zum Öffnen landen die
  Dateien unter `~/.cache/kielmail/attachments/` (nur für den Nutzer
  lesbar) und werden beim Beenden gelöscht.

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

### In Nachricht suchen

- `Strg+F` öffnet unter den Karten eine kleine Leiste. Gesucht wird in der
  angezeigten Unterhaltung, wörtlich und ohne Rücksicht auf Groß- und
  Kleinschreibung. `Enter` springt zum nächsten Treffer, `Umschalt+Enter`
  zum vorigen, `Escape` schließt die Leiste.
- Auch **zugeklappte Mails und ausgeblendete Zitate** werden durchsucht.
  Ein Treffer dort klappt die Stelle automatisch auf.

### GnuPG beim Lesen

- Unterstützt wird **PGP/MIME**. Inline-PGP (`-----BEGIN PGP MESSAGE-----`
  im Text) wird unverändert als Text angezeigt und nicht geprüft, weil sich
  dort unsignierter Text leicht als signiert ausgeben lässt. Kein S/MIME.
- **Abzeichen der Signatur:**
  - **Signatur gültig:** Signatur stimmt, und der Schlüssel ist genau für die
    Absenderadresse bestätigt. Ein anderer bestätigter Eintrag im Schlüssel
    reicht nicht, denn der Besitzer kann jederzeit fremde Adressen eintragen.
  - **gültig, Schlüssel nicht bestätigt:** Signatur stimmt, aber der Schlüssel
    ist nicht (oder nicht für diese Adresse) bestätigt, abgelaufen oder enthält
    die Absenderadresse nicht.
    Der Tooltip nennt den Grund und den Fingerabdruck.
  - **Signatur ungültig:** Mail verändert, Schlüssel widerrufen oder Aufbau
    der Mail nicht eindeutig (z. B. weitere, unsignierte Teile).
  - **Schlüssel fehlt:** Der öffentliche Schlüssel ist nicht vorhanden.
  - **Mehrere Signaturen** in einer Mail werden einzeln bewertet. „Gültig“
    heißt: Eine davon erfüllt allein alle Bedingungen, und keine ist ungültig.
    Sonst könnte ein bestätigter Schlüssel für eine fremde Absenderadresse
    bürgen.
- KielMail lädt **nie Schlüssel aus dem Netz**.
- **Entschlüsseln nur per Klick** auf „Entschlüsseln“ in der Karte. Der
  Klartext bleibt im Arbeitsspeicher und kommt nicht in den Suchindex. Er
  wird beim Wechsel der Unterhaltung vergessen; `gpg-agent` merkt sich die
  Passphrase eine Weile selbst.
- **Passphrase:** KielMail gibt `gpg` zunächst kein Terminal, damit
  `pinentry` ein eigenes Fenster öffnet und nicht im Startterminal hinter
  KielMail fragt. Nur wenn kein Fenster möglich ist, wird das Startterminal
  genutzt, mit einem Hinweis in der Statuszeile.
- **Anhänge entschlüsselter Mails** werden nicht geöffnet, denn dafür wäre
  eine Kopie auf der Platte nötig. Ein Klick fragt, wohin sie gespeichert
  werden sollen.

### Text markieren und kopieren

- Text wird mit der Maus markiert und mit `Strg+C`, über Bearbeiten →
  Kopieren oder per **Rechtsklick → Kopieren** kopiert. Das Menü im Text
  bietet außerdem „Alles markieren“. „Ausschneiden“ steht dort ausgegraut,
  denn eine empfangene Mail wird nicht verändert.
- Im **Schreibfenster** (Text, An, Kopie, Blindkopie, Betreff) bietet ein
  Rechtsklick auf markierten Text Kopieren und Ausschneiden.
- Lädt KielMail die Liste neu (z. B. nach einem Abruf), bleibt die
  Markierung erhalten.

### Links

- `http://`, `https://` und `mailto:` im Mailtext werden unterstrichen, ein
  Tooltip zeigt das Ziel. Ein **einfacher Klick** öffnet sie, Webadressen im
  Browser, `mailto:` im Schreibfenster. Beim Ziehen zum Markieren öffnet sich
  nichts. Andere Linkarten werden nie geöffnet.
- Von einem `mailto:`-Link übernimmt KielMail nur **An und Betreff**. Teile wie
  `bcc`, `body` oder `attach` werden ignoriert.
- Reine HTML-Mails: Klickbar sind nur Adressen, die sichtbar im Text stehen.
  Für verlinkte Wörter bleibt „Im Browser öffnen“.

## 5. Darstellung von Mails

- Hat eine Mail einen Textteil, wird **der Textteil** angezeigt
  (Ausnahmen: leerer Textteil und HTML-Quellcode darin, siehe unten).
- Reine HTML-Mails werden mit `w3m -dump` in Text umgewandelt.
- **Große Lücken kürzen:** w3m rechnet mit einer sehr breiten Seite
  (`-cols 400`), damit es Absätze nicht selbst umbricht. Zentrierter Text
  bekommt dadurch rund 160 Leerzeichen davor, und bei Tabellen mit
  `width="100%"` stehen die Spalten ähnlich weit auseinander.
  `data/unindent.awk` läuft im mblaze-Filter direkt hinter w3m und wirkt
  damit überall gleich (Karte, Vorschau, Zitat, entschlüsselte Mails),
  aber nie auf Textteile. Als groß gilt eine Lücke ab 40 Leerzeichen:
  - Am Zeilenanfang: In jedem Block (getrennt durch Leerzeilen) wird die
    kleinste große Einrückung abgeschnitten. Listen und Code behalten ihre
    Form. Kleinere Einrückungen bleiben und zählen nicht mit, z. B. die
    Zeile `*` eines Zählpixels.
  - In der Zeile: Die Lücke wird auf drei Leerzeichen gekürzt.

  In Kauf genommen: Zentrierte Überschriften stehen links, und die Spalten
  breiter Tabellen stehen nicht mehr genau untereinander.
- **Leerer Textteil:** Manche Newsletter schicken neben dem HTML-Teil einen
  `text/plain`-Teil ohne Inhalt. Auch eine solche Mail wird überall wie eine
  reine HTML-Mail behandelt. Als leer gilt ein Textteil nur aus Leerraum,
  geschützten Leerzeichen (U+00A0) und unsichtbaren Zeichen (U+200B bis
  U+200D, U+FEFF). Ein einziges sichtbares Zeichen genügt, und der Textteil
  bleibt. Textdateien im Anhang zählen nicht mit. Bedingung 2 unten gilt
  genauso.
- **HTML-Quellcode im Textteil:** Manche Absender schreiben versehentlich
  HTML in den `text/plain`-Teil. Eine solche Mail wird wie eine reine
  HTML-Mail behandelt (Karte, Vorschau, Antworten, Weiterleiten; Hinweis
  mit den Browser-Links). Beide Bedingungen müssen erfüllt sein:
  1. Der Textteil enthält HTML-Quellcode. Dafür gibt es drei Regeln
     (Groß-/Kleinschreibung egal):
     - **Ganze Seite:** Der Text beginnt mit `<!DOCTYPE html` oder `<html`
       (Leerraum und BOM davor erlaubt).
     - **Mittendrin:** Der Text enthält irgendwo ein schließendes Tag
       `</table>`, `</tr>`, `</td>`, `</th>`, `</div>`, `</span>`,
       `</font>` oder `</p>`, und im mit w3m umgewandelten HTML-Teil ist
       kein solches Tag als Text sichtbar. Ist dort eines sichtbar, zeigt
       der Absender absichtlich HTML-Code, und der Textteil bleibt.
       Textdateien im Anhang zählen auf beiden Seiten nicht. Ohne w3m oder
       bei leerem Ergebnis von w3m bleibt der Textteil ebenfalls stehen,
       damit der lesbare Text nicht verloren geht.
     - **Stile und Skripte:** Der Text enthält Inhalt aus einem `<style>`-
       oder `<script>`-Block des HTML-Teils, der im umgewandelten HTML-Teil
       nicht sichtbar ist. Das passiert, wenn der Absender aus dem HTML-Teil
       nur die Tags entfernt. Verglichen wird stückweise (bis zur nächsten
       schließenden geschweiften Klammer, ab 10 Zeichen), ohne Leerraum und
       ohne Zeichen außerhalb von ASCII. CSS-Code, der in keinem solchen
       Block steht oder auch im HTML-Teil zu lesen ist, ist Absicht, und der
       Textteil bleibt. Für Anhänge, ohne w3m und bei leerem Ergebnis von
       w3m gilt dasselbe wie bei „Mittendrin“.
  2. Dieselbe `multipart/alternative`-Gruppe enthält einen
     `text/html`-Teil (auch in einem `multipart/related` darin). Ein Teil
     mit Dateinamen ist ein Anhang und zählt nicht. Ohne HTML-Teil bleibt
     der Quellcode stehen.

  Umsetzung (auch für leere Textteile): `message::use_html_part` prüft den
  Text, den `mshow` ohnehin liefert. Nur wenn eine der Regeln dort zutrifft,
  die erste Zeile des Textes leer ist oder der Text nach Code aussieht
  (geschweifte Klammer oder Semikolon am Zeilenende), liest KielMail die Liste
  der Teile und ruft `mshow` noch einmal mit `-A text/html:…` auf
  (HTML-Teil bevorzugt).
  Für normale Mails läuft kein weiteres Programm. Entschlüsselte Mails
  gehen dabei wie immer nur durch Pipes; den Browser-Hinweis gibt es bei
  ihnen nicht, wie bei verschlüsselten reinen HTML-Mails.
- **Keine weiteren Erkennungsregeln** (entschieden 31.12.2026): Für kaputte
  Textteile kommen künftig keine Regeln mehr dazu. Die drei Fälle oben
  (leer, HTML-Quellcode, Stile und Skripte) bleiben die einzigen. Zeigt
  KielMail einen anderen kaputten Textteil an, hilft „Im Browser öffnen“.
- **„Im Browser öffnen“** zeigt bei Bedarf das HTML-Original. Hat eine Mail
  einen HTML-Teil, ist der Eintrag immer verfügbar, auch wenn KielMail den
  Textteil anzeigt (Ausnahmen: ohne xdg-open und bei verschlüsselten Mails).
- Bilder von fremden Servern werden nie nachgeladen.

### Im Browser öffnen

Für HTML-Mails, die w3m nicht brauchbar darstellt.

- Zwei Einträge, im Menü „Mehr“ bzw. Rechtsklick der Karte und im Menü
  „Ansicht“ (dort für die neueste Mail der gewählten Unterhaltung):
  - **„Im Browser öffnen“**: fremde Inhalte gesperrt. KielMail setzt
    eine Content-Security-Policy (`default-src 'none'`, Stile und
    eingebettete `data:`-Bilder erlaubt) an den Anfang der Datei; der
    Browser lädt keine Bilder, Skripte oder Schriften aus dem Netz.
    Links lassen sich trotzdem anklicken.
  - **„Im Browser öffnen, mit Bildern“**: lädt Bilder, Stile und
    Schriften nach (auch Zählpixel). Nur auf ausdrücklichen Wunsch.
    Skripte bleiben gesperrt (CSP `script-src 'none'`), denn ein Skript
    könnte auf eine fremde Seite umleiten.
  - **In beiden Fällen** entschärft KielMail vorher, was die CSP nicht
    abdeckt (sie verhindert keine Navigation):
    - Jedes `http-equiv` (beliebige Schreibung) wird zu
      `data-kielmail-removed`. Damit wirkt kein
      `<meta http-equiv="refresh">`, der sonst sofort eine fremde Seite
      lädt und dem Absender das Lesen der Mail und die IP-Adresse verrät.
    - Jedes `<link>` wird zum wirkungslosen `<kielmail-removed-link>`,
      wegen `rel="dns-prefetch"` und `rel="preconnect"`. Externe
      Stylesheets entfallen damit; HTML-Mails setzen Stile ohnehin
      inline.
- **Reine HTML-Mails** (kein oder ein leerer Textteil, oder HTML-Quellcode darin) zeigen über dem Text eine graue
  Zeile „Diese Mail ist nur als HTML verfügbar.“ mit den Links
  „Im Browser öffnen“ und „mit Bildern“.
- Umsetzung: `mshow -t` findet den ersten `text/html`-Teil, `mshow -O`
  schreibt ihn dekodiert heraus, der Zeichensatz kommt aus dem Kopf des
  Teils (`mshow -r -O`), sonst aus einem `<meta … charset=…>` im HTML.
  `iconv` (aus libc-bin, immer vorhanden) wandelt das HTML immer nach
  UTF-8, damit die Prüfungen oben auch bei UTF-16/UTF-32 oder
  ISO-2022-JP greifen; vorangestellt wird `<meta charset="utf-8">`.
  Ohne Zeichensatz gilt UTF-8, bei ungültigem UTF-8 windows-1252.
  Kennt `iconv` den Zeichensatz nicht, wird die Mail nicht geöffnet
  (Meldung in der Statuszeile).
  Die Datei liegt unter `~/.cache/kielmail/browser/` (nur für den
  Nutzer lesbar) und wird beim Beenden gelöscht. Geöffnet wird mit
  `xdg-open`; ohne xdg-open sind die Einträge ausgegraut.
- Eingebettete Bilder (`cid:`) erscheinen im Browser nicht.
- Mails mit `format=flowed` (RFC 3676) werden zu Absätzen
  zusammengefügt, die sich der Spaltenbreite anpassen. Das erledigt
  `mflow` (mblaze) als Filter für `text/plain` mit sehr großer Breite;
  jeder Absatz wird eine Zeile, die das `text`-Widget umbricht. Andere
  Mails gibt mflow unverändert aus.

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
- **Quelle: Google Fonts** (github.com/google/fonts, `ofl/courierprime`,
  Version 3.018), nicht das Archiv von quoteunquoteapps.com (2013).
  Dort haben 4 Zeichen doppelte bzw. dreifache Breite; weil die Schrift
  als nichtproportional markiert ist, setzt Xft dadurch **jedes**
  Zeichen dreimal so breit.
- Getestet mit `tests/schrifttest.tcl` (hell und dunkel).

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
  hell `#8A8A8A`, dunkel `#999999`.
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
| Grund    | `#F9FAFA` | `#343D46` |
| Text     | `#1E2124` | `#DCDDDC` |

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
- Geschrieben wird im **eigenen, einfachen Editor** (Textfeld des
  Fensters). Ein externer Editor läuft nur, wenn er ausdrücklich
  eingestellt ist (siehe „Eigener und externer Editor“).

Verworfen: Antwortfeld unten in der Unterhaltung wie bei Geary
(in Tk fummelig, nur eine Antwort gleichzeitig möglich).

### Aufbau des Fensters

Von oben nach unten:

1. **Werkzeugleiste:** Senden, Anhang, Entwurf speichern, Als Vorlage
   speichern (Abschnitt 23); rechts
   Signieren und Verschlüsseln (Umschaltknöpfe, nur wenn `gpg`
   installiert ist) und „Im externen Editor bearbeiten“ (nur wenn ein
   externer Editor eingestellt ist). Diese drei Knöpfe rechts zeigen nur
   ihr Symbol, ihr Name steht im Tooltip. So passt die Leiste in die
   Standardbreite des Fensters.
2. **Kopffelder:**
   - Von: Auswahlliste mit jeder Adresse jedes Kontos als
     „Name <Adresse>“: erst die Hauptadresse, dann die weiteren Adressen
     des Kontos (Abschnitt 13). Bei Antworten und Weiterleiten ist das
     Konto vorgewählt, auf dem die Mail eingegangen ist, und die Adresse
     nach „Absender bei Antworten“ (unten). Beim neuen Verfassen, aus
     einem Link und aus einer Vorlage gilt die Hauptadresse. Nur ein
     anderes Konto tauscht die Signatur; eine andere Adresse desselben
     Kontos ändert nur die Zeile `From`. Ein Entwurf behält seine Adresse.
   - An, Kopie, Blindkopie: mit Adressvervollständigung (Abschnitt 14).
   - Blindkopie: normalerweise ausgeblendet, bei Bedarf einblendbar
     (Knopf „Blindkopie“ rechts neben Kopie). Ihre Adressen werden nie
     gesammelt. Ausgeblendet wird sie
     auch nicht verschickt.
   - Betreff.
   - Anhänge: Zeile nur sichtbar, wenn es Anhänge gibt; jeder Anhang
     mit Name, Größe und Knopf zum Entfernen. Hinzufügen über Knopf und
     Dateidialog (Ziehen und Ablegen kann Tk 8.6 nicht ohne Erweiterung).
3. **Textfeld:** Courier Prime, Zitatfarben und graue Signatur wie im
   Lesefenster (Abschnitte 6 und 7), Einfärbung während des Tippens.

### Eigener und externer Editor

- **Eigener Editor:** das Textfeld mit Rückgängig, Wiederholen,
  Ausschneiden, Kopieren, Einfügen und einer einfachen Leiste für
  Suchen und Ersetzen (`Strg+F`, wirkt im Schreibfenster auf dessen Text).
- **Externer Editor nur auf ausdrücklichen Wunsch:** Ohne Eintrag unter
  Bearbeiten → Einstellungen (`Strg+,`) startet KielMail nie ein fremdes
  Programm und sucht auch keines. `$VISUAL` und `$EDITOR` werden nicht
  ausgewertet.
- Eingestellt werden der Befehl (z. B. `micro` oder `code --wait`) und,
  ob er in einem Terminal läuft (`external_editor`, `external_terminal`
  in `[general]`). Das Terminal ist `$TERMINAL` oder das erste gefundene
  aus `lib/exteditor.tcl`, jeweils mit den Optionen, die es auf das Ende
  des Editors warten lassen. Aufruf ohne Shell, mit einzelnen Argumenten,
  die Datei als letztes Argument.
- Der Dialog „Einstellungen“ hat drei Reiter: **Allgemein** (Sprache,
  Standard-Mailprogramm, Start beim Anmelden), **Schreiben** (Antworten, Anhänge) und **Editor**
  (externer Editor). Bei einem Fehler zeigt er den Reiter des Feldes.
- Der Dialog „Einstellungen“ prüft beim Speichern, ob der Befehl lesbar
  und vorhanden ist und ob es bei Bedarf ein Terminal gibt. Sonst bleibt
  er mit einer Meldung offen.
- Erst mit Eintrag erscheint rechts in der Werkzeugleiste der Knopf
  **„Externer Editor“** (Tooltip „Im externen Editor bearbeiten“), den
  man pro Mail anklickt.
- Bearbeitet wird nur der Mailtext samt Zitat und Signatur, in einer
  privaten temporären Datei, die danach gelöscht wird.
- Währenddessen sind Text, Senden und Speichern dieses Fensters gesperrt,
  ein Hinweis erklärt warum. Beim Schließen fragt KielMail nach.
- Danach ersetzt der neue Text den alten, `Strg+Z` holt die vorige
  Fassung zurück. Unverändert: nichts geschieht. Endet der Editor mit
  einem Fehler, bleibt der alte Text und es gibt eine Meldung. Ein vom
  Editor entferntes Leerzeichen in `-- ` setzt KielMail wieder ein.

### Antworten

- **Standard: Antwort unter dem Zitat** (wie bei Mutt). Der Cursor
  steht beim Öffnen unter dem Zitat. Unnötige Teile des Zitats
  entfernt der Nutzer selbst.
- **Einstellung: Antwort über dem Zitat** (wie bei Outlook und den
  meisten Webmailern), unter Bearbeiten → Einstellungen. Die Signatur
  steht dann über dem Zitat.
- Einleitungszeile über dem Zitat: „Am <Datum> schrieb <Name>:“
  (übersetzbar über `msgcat`).
- **Betreff:** `Re: ` davor. Vorhandene Kürzel (`Re:`, `AW:`) werden
  nicht verdoppelt.
- **Welche Mail:** Die Knöpfe einer Karte gelten für genau diese Karte.
  Menü, Werkzeugleiste und die Tasten `r` und `g` antworten auf die
  neueste **fremde** Mail der Unterhaltung.
- **Absender bei Antworten** (von Dieter entschieden 16.12.2026): Unter den
  Adressen des Kontos (Hauptadresse und weitere Adressen, Abschnitt 13)
  gewinnt die erste, die in `To` der Originalmail steht, dann in `Cc`, dann
  in `Delivered-To`. Groß- und Kleinschreibung zählen nicht; übernommen wird
  die Schreibweise aus dem Konto. Steht die Hauptadresse in `To` vor einem
  Alias, bleibt es also bei der Hauptadresse. Findet sich nichts, gilt die
  Hauptadresse. Weiterleiten wählt den Absender genauso.
- Weitere Adressen zählen überall als **eigene Adressen**: „Allen
  antworten“ lässt sie weg, und eine Mail von einem Alias gilt als eigene
  Mail (Antwortziel, Kartenansicht).

### Weiterleiten

- **Im Text, nicht als `.eml`-Anhang:** Der Originaltext steht unzitiert
  unter der Zeile „Weitergeleitete Nachricht“ und einem Block mit Von,
  Datum, Betreff und An. Er lässt sich vor dem Senden bearbeiten.
- **Anhänge** der Originalmail werden mitgenommen und stehen in der
  Anhangzeile, wo sie einzeln entfernt werden können.
- **Betreff:** `Fwd: ` davor. Vorhandene Kürzel (`Fwd:`, `WG:`) werden
  nicht verdoppelt.
- Menü, Werkzeugleiste und die Taste `f` nehmen die neueste Mail der
  Unterhaltung, die Knöpfe einer Karte genau diese Karte.
- Die eigene **Signatur** steht unter dem weitergeleiteten Text, denn
  Mailprogramme behandeln alles nach `-- ` als Signatur.
- Eine Weiterleitung beginnt eine neue Unterhaltung (kein `In-Reply-To`,
  keine `References`).
- Die Anhänge werden in einen eigenen Ordner unter
  `~/.cache/kielmail/attachments` kopiert (Rechte `0700`, Namen bereinigt,
  `>` wird zu `_`). Er wird beim Schließen des Fensters gelöscht.
- **Die Signatur einer signierten Mail** (GnuPG, S/MIME) wird nicht
  mitgenommen, sie passt nicht mehr zum weitergeleiteten Text. Gemeint ist
  nur der zweite Teil von `multipart/signed`. Eine Signaturdatei, die jemand
  angehängt hat (z. B. `datei.zip.asc`), ist ein Anhang wie jeder andere.
- **Angehängte Mails** (`message/rfc822`) gelten als ein Anhang. Ihr Text
  kommt nicht in den eigenen Text (auch nicht ins Zitat beim Antworten und
  nicht in einen geöffneten Entwurf), und ihre Anhänge werden nicht einzeln
  mitgenommen. Ohne Dateinamen heißt eine solche Mail `message.eml`. Auf
  der Karte ist ihr Text weiterhin zu lesen.
- **Ausführbare Anhänge:** Beim Senden fragt KielMail nach, Voreinstellung
  „Nein“. Das gilt für weitergeleitete **und** selbst hinzugefügte Dateien.
  Erkannt werden sie an der Endung (Liste in `lib/attach.tcl`), am
  Ausführungsrecht und am Dateianfang (`#!`, ELF).

### Größe von Anhängen

- Unter Bearbeiten → Einstellungen steht eine Grenze in ganzen MB
  (`attachment_limit` in `[general]`). Sie gilt für alle Konten, leer
  bedeutet keine Prüfung.
- Gezählt wird die **Summe der Dateigrößen**, wie sie der Dateimanager
  zeigt. Ein Hinweis erklärt, dass die Kodierung eine Mail rund ein
  Drittel größer macht: 10 MB beim Anbieter sind etwa 7 MB an Dateien.
- **Beim Anhängen** fragt KielMail „Die Anhänge sind größer als X MB.
  Trotzdem anhängen?“, Voreinstellung „Nein“. Bei „Nein“ wird nichts aus
  dieser Auswahl hinzugefügt.
- **Beim Senden** kommt die Frage „Trotzdem senden?“ nur, wenn die Größe
  noch nicht bestätigt wurde, etwa bei Weiterleitungen, Entwürfen und
  Vorlagen.

### Signatur

- Wird beim Öffnen des Fensters aus den Kontoeinstellungen eingefügt,
  mit Trennzeile `-- `. Beim Wechsel des Kontos unter „Von“ wird sie
  ausgetauscht. Ihr Bereich (Leerzeile, `-- `, Text) liegt zwischen den
  Text-Marken `sigstart` und `sigend`; was davor oder dahinter getippt
  wird, gehört nicht dazu.
- Schließen eines Fensters mit ungesendetem Inhalt fragt: „Als Entwurf
  speichern“, „Verwerfen“ oder „Abbrechen“ (siehe „Entwürfe und gesendete
  Mails“).
- Beim Senden prüft KielMail, ob die Trennzeile vor der Signatur genau
  `-- ` lautet, und korrigiert sie notfalls.

### Signieren

- Umschaltknopf **Signieren** in der Werkzeugleiste, nur mit `gpg`. Er ist
  vorbelegt mit „Standardmäßig signieren“ des Kontos und folgt beim Wechsel
  des Absenders dem neuen Konto. Ohne Schlüssel im Konto ist er ausgegraut.
- Ein **Entwurf merkt sich**, ob „Signieren“ an- oder ausgeschaltet war. Beim
  Öffnen gilt der gemerkte Stand statt der Voreinstellung des Kontos (von
  Dieter entschieden 28.12.2026). Er steht als Kopfzeile `X-KielMail-Sign`
  (`yes`/`no`) nur im Entwurf, nie in gesendeten Mails oder Vorlagen. Das
  Umschalten zählt als Änderung des Entwurfs. Hat das Konto keinen Schlüssel,
  wird nichts gemerkt.
- Gesendet wird PGP/MIME (`multipart/signed`), mit Text und Anhängen. Die
  Signatur schützt diese Inhalte, **nicht** Betreff und Empfänger.
- Die Passphrase fragt `gpg-agent` ab. Bricht man ab oder schlägt das Signieren
  fehl, wird **nichts gesendet** und das Fenster bleibt offen.
- `signature.asc` erscheint in der Karte nicht als Anhang.

### Verschlüsseln

- Nur möglich, wenn für **alle** Empfänger ein öffentlicher Schlüssel
  vorhanden ist. Fehlt einer, nennt KielMail vor dem Senden die
  betroffenen Empfänger und sendet nicht.
- Bei einem **nicht bestätigten Schlüssel** fragt KielMail vor dem Senden
  nach und zeigt Adresse und Fingerabdruck.
- Die Mail wird immer auch für den eigenen Schlüssel verschlüsselt, damit
  sie in Gesendet lesbar bleibt. Blindkopien bleiben verborgen.
- Der **Betreff bleibt lesbar**.
- **Keine Entwürfe:** Ist „Verschlüsseln“ eingeschaltet, speichert KielMail
  keinen Entwurf und keine Vorlage, auch nicht automatisch, damit kein Klartext
  auf den Server gelangt. Beim Schließen warnt es, dass der Text verloren geht.
  Gibt es schon einen unverschlüsselten Entwurf, bietet es an, ihn zu löschen.
  Das gilt auch, wenn der Schalter erst betätigt wird, während ein Entwurf oder
  eine Vorlage gerade gebaut wird: Dann wird nichts mehr gespeichert.
- **Während des Sendens** sind „Signieren“, „Verschlüsseln“ und „Von“ gesperrt.
  Es zählt, was beim Klick auf „Senden“ eingestellt war.
- **Bekannte Einschränkung:** Gibt es Blindkopie-Empfänger, sehen die Empfänger
  einer verschlüsselten Mail zwar nicht, *wer* sie bekommt, aber *wie viele*
  es sind. OpenPGP legt für jeden Schlüssel ein eigenes Paket in die Mail; bei
  Blindkopien fehlt darin nur die Schlüsselkennung. Das bleibt so (von Dieter
  entschieden 22.12.2026).
- **Antworten und Weiterleiten** einer verschlüsselten Mail: KielMail
  entschlüsselt sie bei Bedarf zuerst, das Zitat enthält den Klartext, und
  „Verschlüsseln“ ist eingeschaltet. Ausschalten geht nur nach einer Rückfrage.
- **Anhänge** einer verschlüsselten Mail werden beim Weiterleiten nicht
  übernommen, weil dafür Klartext-Dateien nötig wären. Das Fenster nennt sie;
  man kann sie speichern und selbst anhängen.
- Verschlüsselte **Entwürfe und Vorlagen** anderer Programme lassen sich nicht
  zum Bearbeiten öffnen, damit beim Speichern nichts verloren geht.
- Der **externe Editor** ist gesperrt, solange „Verschlüsseln“ an ist, denn er
  arbeitet auf einer unverschlüsselten temporären Datei.
- Schlägt das Verschlüsseln fehl oder fehlt ein Schlüssel, wird **nichts**
  gesendet. Der Knopf schaltet sich nie von selbst aus, auch nicht beim
  Wechsel auf ein Konto ohne Schlüssel.

### Entwürfe und gesendete Mails

- Entwürfe werden jede Minute automatisch im Entwürfe-Ordner gesichert,
  aber nur, wenn sich etwas geändert hat. Diese Sicherung ist lokal.
- **Zum Server** gehen Entwürfe nach „Entwurf speichern“, beim Schließen
  und mit dem normalen Abruf. Sie liegen dort unverschlüsselt.
- Ein Fenster hat höchstens **einen** Entwurf: Jedes Speichern ersetzt
  ihn. Nach dem Senden wird er gelöscht.
- **Schließen:** Ohne neue Änderungen schließt das Fenster ohne Frage.
  Sonst: „Als Entwurf speichern“, „Verwerfen“ oder „Abbrechen“. Dasselbe
  gilt für jedes offene Fenster beim Beenden von KielMail; „Abbrechen“
  bricht das Beenden ab.
- **Verwerfen** löscht nur die automatische Sicherung. Ein zuvor bewusst
  gespeicherter Entwurf kommt in seiner alten Fassung zurück.
- **Anhänge** werden im Entwurf mitgespeichert.
- **Öffnen:** Im Entwürfe-Ordner mit `Enter`, Doppelklick oder über das
  Rechtsklickmenü, auf einer Karte auch über „Mehr“. Ein einfacher Klick
  zeigt den Entwurf nur an. Ist er schon offen, kommt sein Fenster nach
  vorn. Er bekommt keine zweite Signatur.
  - Enthält der Entwurf Teile ohne Dateinamen (z. B. Bilder im Text, von einem
    anderen Programm), sagt KielMail beim Öffnen, dass sie beim Speichern
    verloren gehen. Dasselbe gilt für Vorlagen.
- Unfertige Empfänger (z. B. `Hans`) bleiben im Entwurf erhalten; geprüft
  wird erst beim Senden.
- Entwürfe mit HTML (z. B. aus dem Webmail): KielMail öffnet die
  Textfassung und weist darauf hin, dass die Formatierung beim Speichern
  oder Senden verloren geht.
- msmtp verschickt nur. Die Kopie im Gesendet-Ordner legt KielMail
  selbst im lokalen Maildir an; mbsync lädt sie beim nächsten Abruf
  auf den Server.
- **Senden:** `msmtp -C … -a <konto> --from=<absender> -t
  --remove-bcc-headers=on` im
  Hintergrund (Text, Felder und Knöpfe gesperrt, Statuszeile „wird gesendet“). msmtp
  liest die Empfänger aus To, Cc und Bcc und entfernt die Bcc-Zeile;
  die Kopie im Gesendet-Ordner behält sie (wie bei anderen Programmen).
- Vorher geprüft: mindestens ein Empfänger, jede Adresse gültig
  (Kommas in Anführungszeichen trennen nicht), ohne Betreff eine
  Rückfrage.
- **Schlägt der Versand fehl** (msmtp endet mit Fehler, z. B. kein Netz oder
  SMTP-Fehler), legt KielMail die Mail **unverändert samt Anhängen im
  Entwürfe-Ordner** ab, nicht in „Gesendet“ (von Dieter entschieden
  16.12.2026). Gespeichert wird die Fassung, die beim Klick auf „Senden“
  gebaut wurde (vor Signieren und Verschlüsseln). So ist sie auch dann
  vollständig, wenn das Fenster während des Sendens geschlossen wurde und
  die Kopien weitergeleiteter Anhänge schon gelöscht sind. Der neue Entwurf
  ersetzt den bisherigen Entwurf des Fensters.
  - Meldung: „Senden fehlgeschlagen. Die Mail liegt in den Entwürfen.“, darunter
    die Meldung von msmtp (unübersetzt).
  - Das Fenster **bleibt offen** und hat jetzt diesen Entwurf: Ein neuer
    Versuch geht direkt mit „Senden“, danach wird der Entwurf gelöscht.
    Schließen ohne weitere Änderung fragt nicht nach, der Entwurf bleibt.
  - **Mit „Verschlüsseln“** wird nichts gespeichert (siehe „Verschlüsseln“).
    Meldung: „Senden fehlgeschlagen. Die Mail wurde nicht als Entwurf
    gespeichert, weil sie verschlüsselt werden soll.“
  - Lässt sich der Entwurf nicht speichern, sagt die Meldung das; ein
    älterer Entwurf bleibt dann erhalten.
- **Zeitgrenze** (von Dieter bestätigt 22.12.2026): Kommt der Versand
  **2 Minuten lang nicht voran**, beendet
  KielMail msmtp und verfährt wie bei jedem anderen Fehler (Mail in die
  Entwürfe, Meldung mit Hinweis auf den Schlüsselbund).
  - Gezählt wird nur Stillstand: msmtp nimmt nichts mehr von der Mail ab und
    schreibt nichts. Ein langes, langsames Hochladen läuft weiter.
  - Antwortet der Server nicht, bricht msmtp schon selbst nach 30 Sekunden ab
    (`timeout` in der msmtprc). Die Grenze ist vor allem für das Warten auf
    das Passwort da, z. B. bei gesperrtem Schlüsselbund.
  - Für die Passphrase beim Signieren gilt sie nicht: Dort steht ein Fenster
    von `pinentry` offen, das man abbrechen kann.
- **Beenden, während eine Mail gesendet wird** (von Dieter entschieden
  17.12.2026): KielMail fragt „Warten, dann beenden“ oder „Senden abbrechen“.
  Es läuft nie unsichtbar weiter und lässt msmtp nie allein zurück.
  - **Warten** (Voreinstellung, auch `Esc`): KielMail bleibt normal bedienbar
    und beendet sich, sobald die Mail verschickt ist. Schlägt der Versand fehl,
    bleibt es offen und zeigt die übliche Meldung. Nochmaliges Beenden fragt neu.
  - **Abbrechen** beendet genau diesen msmtp-Prozess und legt die Mail wie bei
    einem fehlgeschlagenen Versand in die Entwürfe, dann endet KielMail. Mit
    „Verschlüsseln“ wird nichts gespeichert, die Frage weist darauf hin. Lässt
    sich der Entwurf nicht speichern, bleibt KielMail offen.
  - Ist msmtp in diesem Moment schon fertig, gilt die Mail als gesendet. Kurz
    davor kann der Server sie schon angenommen haben; das lässt sich nicht
    feststellen, darum steht es in der Frage.
  - Wird die Mail fertig, während die Frage offen ist, schließt sich die Frage
    und KielMail beendet sich.
  - Kein Postausgang, kein automatisches erneutes Senden.
- Nach Erfolg schließt das Fenster,
  die Kopie liegt mit Flag `S` in `cur/` des Gesendet-Ordners, Abruf
  nach 5 Sekunden. Wird das Fenster während des Sendens geschlossen,
  wird die Kopie trotzdem angelegt.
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
  - Umbrochen wird nur dort, wo der Text seine Bedeutung behält: nie vor
    `>` (würde zum Zitat), vor `From ` oder einem Leerzeichen und nie so,
    dass eine Zeile nur `-- ` lautet (würde zur Signatur).
  - Zitierte Zeilen und die Signatur werden **nicht** neu umbrochen
    (Tabellen und ASCII-Kunst bleiben heil).
- Kopfzeile: `Content-Type: text/plain; charset=utf-8; format=flowed`.
- Die Transferkodierung muss Leerzeichen am Zeilenende sicher erhalten
  (z. B. `quoted-printable`). Siehe Abschnitt 7, Warnhinweis.
- **Kodierung mit `mmime` (mblaze):** Der Text immer mit `mmime -r`
  (quoted-printable, erhält Leerzeichen am Zeilenende); gibt es
  Anhänge, baut ein zweiter Aufruf von `mmime` die multipart-Mail aus
  Zeilen `#typ pfad>name`, und KielMail setzt den kodierten Text als
  ersten Teil davor. KielMail ergänzt nur `; format=flowed` im
  `Content-Type` des Textteils. MIME-Typ der Anhänge mit `file`.
- **Anhänge mit Leerzeichen am Zeilenende:** `mmime` schickt reine
  ASCII-Dateien unverändert als `7bit`. Entfernt ein Server Leerzeichen am
  Zeilenende, wäre der Anhang verändert und die eigene Signatur ungültig.
  Solche Teile kodiert KielMail deshalb neu als `quoted-printable`, ebenfalls
  mit `mmime -r`. Ausnahme: angehängte Mails (`message/…`), dort ist das nicht
  erlaubt (RFC 2046).
- **Angehängte Mails bleiben Byte für Byte gleich**, egal in welcher
  Kodierung ihr Text steht. Die fertige Mail wird deshalb überall als
  Bytes weitergereicht, nie als Text. Nur Zeilenenden CR LF werden zu LF:
  Beim Versand endet ohnehin jede Zeile auf CR LF.
- **Sicherheit:** `mmime` liest im Modus mit Anhängen jede Zeile, die
  mit `#` beginnt, als „hänge diese Datei an“. Der Mailtext geht
  deshalb **nie** in diesem Modus durch `mmime`; sonst könnte eine Zeile
  im (auch weitergeleiteten) Text beliebige lokale Dateien anhängen.
- Die Trennzeile der Signatur wird beim Senden zu genau `-- ` (letzte
  Zeile, die nur aus `--` besteht). Andere Leerzeichen am Ende harter
  Zeilen werden entfernt, sonst läsen Empfänger sie als weiche Umbrüche.
- Zeilen, die mit einem Leerzeichen oder `From ` beginnen, bekommen ein
  Leerzeichen davor (Space-Stuffing, RFC 3676), auch in der Signatur.
  Eingerückte Zitate (`>  Text`) bekommen nur in Entwürfen und Vorlagen
  eines dazu, weil `mflow` ihnen beim Öffnen eines zu viel nimmt.
- Eigene Kopfzeilen des Kontos (Abschnitt 13) stehen nach `User-Agent`.
- Betreff und Absendername mit Nicht-ASCII-Zeichen werden nach RFC 2047
  kodiert (`lib/mime.tcl`), ebenso die Namen in An, Kopie und Blindkopie
  (`outgoing::encode_recipients`), denn `mmime` würde das Anführungszeichen
  von `"Müller, Eva"` mitkodieren. Geteilt werden dabei die UTF-8-Bytes, nicht
  die Zeichen: Tcl 8.6 hält Emojis intern als zwei Hälften, ein Schnitt
  dazwischen würde sie zerstören.

## 9. Logo und Farbmodus

- Logo: Bark (angelehnt an die Gorch Fock), eigene Zeichnung.
  - Vorlage: `tools/kielmail-logo-light.svg`, `tools/kielmail-logo-dark.svg`
  - Im Programm: PNG-Dateien, da Tk 8.6 kein SVG kann
    - `images/kielmail-logo-28-*.png` für die Werkzeugleiste
    - `images/kielmail-logo-64-*.png` für Fenstersymbol und „Über KielMail“
  - Neu erzeugen: `tools/logo-erzeugen.py`, danach `rsvg-convert`
- Hell/Dunkel wird zur Laufzeit umgeschaltet und gespeichert.
  Beim Umschalten werden auch Logo und Ordnersymbole getauscht.

### Schalter Hell/Dunkel

- Ganz rechts in der Werkzeugleiste: **Sonne – Schalter – Mond**.
  Schalter links (aus) = hell, rechts (an) = dunkel.
- Umsetzung: `ttk::checkbutton` mit eigenem Stil-Element aus Bildern
  (`ttk::style element create … image`), wie bei ttk-Themes üblich.
  Damit ist er auch per Tab und Leertaste bedienbar.
- Bilder: Schalter aus/an, jeweils für hell und dunkel (4 PNGs),
  dazu Sonne und Mond (Tabler `sun`, `moon`) in beiden Modi.
- Tooltip: „Hell / Dunkel (Strg+D)“.
- `Strg+D` und Menü Ansicht → Hell / Dunkel schalten zusätzlich um;
  der Schalter folgt dem Zustand.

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
  Einstellungen kann sie überschrieben werden; das gilt ab dem nächsten
  Start. Die Liste entsteht aus den Dateien in `msgs/`.
- Fehlt eine Übersetzung, erscheint der englische Text. Das Programm
  läuft trotzdem.
- Datumsangaben werden mit `clock format … -locale` passend zur
  Sprache formatiert.
- Eine neue Sprache erfordert keine Änderung am Code, nur eine neue
  `.msg`-Datei. Übersetzer brauchen keine Tcl-Kenntnisse.
- Den Namen der Sprache für die Auswahlliste in den Einstellungen trägt
  jede `.msg`-Datei selbst in einer Kommentarzeile im Kopf, in ihrer
  eigenen Sprache: `# Language name: Deutsch`. Fehlt die Zeile, erscheint
  das Kürzel (z. B. `nl`). Englisch hat als Sprache des Codes keine Datei.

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
- Als neue Nachricht verwenden (Use as new message) – nur im
  Vorlagen-Ordner, siehe Abschnitt 23

**Konten** (Accounts)
- Konten bearbeiten … (Edit accounts …)
- Kontakte abgleichen (Sync contacts) – startet `vdirsyncer sync`

**Hilfe** (Help)
- Tastenkürzel (Keyboard shortcuts)
- Systemprüfung (System check) – siehe Abschnitt 22
- Nach Updates suchen (Check for updates) – siehe Abschnitt 22
- Fehler melden … (Report a bug …) – siehe Abschnitt 22
- Über KielMail (About KielMail) – Logo, Version, Link zur Homepage,
  Autoren, Copyright mit aktuellem Jahr und Lizenz, untereinander und
  mittig, 500 Pixel breit; Aufbau wie im SVM Journal, Farben aus dem Theme.
  Der Link (`https://kielmail.org/`) öffnet sich nur auf Klick im Browser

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
  - Ist der Schlüsselbund gesperrt, wartet `secret-tool`, bis der Nutzer ihn
    entsperrt. Der Dialog bleibt dabei lebendig, zeigt „Warte auf den
    Schlüsselbund …“ und lässt sich mit „Abbrechen“ befreien. Nach
    2 Minuten gibt KielMail auf und sagt das.
- **Ablage der Mails:** `~/.local/share/kielmail/mail/<kürzel>/`, ein
  Maildir-Baum pro Konto. Bewusst getrennt von einem vorhandenen
  `~/Mail/` (Mutt, eigenes mbsync), damit sich nichts in die Quere kommt.
- **Kürzel des Kontos:** wird beim Anlegen einmal aus dem Kontonamen
  gebildet (Kleinbuchstaben, Umlaute umschrieben, sonst nur `a-z`,
  `0-9`, `-`; z. B. „Privat Schönberg“ → `privat-schoenberg`) und
  bleibt danach fest, auch beim Umbenennen. Es ist nicht sichtbar und
  dient nur als Name für INI-Abschnitt, Mailordner und Signaturdatei.
- **Kein OAuth2.** Gmail und Microsoft-Konten werden vorerst nicht
  unterstützt, da sie OAuth2 verlangen (Browser-Anmeldung,
  Token-Erneuerung, Registrierung beim Anbieter). Anbieter mit
  Passwort-Anmeldung (z. B. united-domains, Posteo, mailbox.org,
  GMX, Web.de) werden unterstützt.

### Einstellungsdatei

- `~/.config/kielmail/kielmail.conf`, INI-Format, von Hand lesbar:
  `#` Kommentar, `[abschnitt]`, `schlüssel = wert`.
- Wird nur als Text gelesen, nie ausgeführt. Ungültige Zeilen werden
  übergangen, fehlende Werte haben Voreinstellungen.
- KielMail schreibt beim Speichern die **ganze Datei neu** (erst in eine
  Hilfsdatei, dann umbenennen). Von Hand eingefügte Kommentare gehen
  dabei verloren; bearbeiten nur, solange KielMail nicht läuft.
- Vor jedem Speichern wird die bisherige Fassung als `kielmail.conf.bak`
  aufgehoben.
- Lässt sich die vorhandene Datei **nicht lesen**, oder ist sie leer, obwohl die
  Sicherung Einstellungen enthält, meldet KielMail das beim Start mit dem Pfad
  der Sicherung und beendet sich. Es überschreibt die Datei nie, sonst wären alle
  Konten weg. Eine fehlende Datei ist kein Fehler (Voreinstellungen).
- Zeilenumbrüche und andere Steuerzeichen in Werten werden zu Leerzeichen.
- **Version:** Bei jedem Speichern trägt KielMail in `[general]` unter
  `version` seine eigene Versionsnummer ein. Beim Start steht dort also die
  Version, die zuletzt gespeichert hat; ein späteres KielMail kann daran alte
  Einstellungen erkennen und umwandeln (gleich nach dem Laden, vor dem ersten
  Speichern). Fehlt der Eintrag, stammt die Datei von 0.21.0 oder älter.
- Abschnitt `[general]`: `version` (siehe oben), `mode` (light/dark),
  `language` (leer = aus `LANG`), `reported_missing` (optionale Programme, zu denen der
  einmalige Hinweis schon kam, Abschnitt 22), `mail_font_size`,
  `show_quotes` (Abschnitt 4), später z. B. `reply_position`.
- Abschnitt `[window]`: `width`, `height` (Fenstergröße in Pixeln),
  `left`, `middle` (Breite der linken und mittleren Spalte). Beim
  Beenden geschrieben; ungültige oder zu kleine Werte werden beim Start
  übergangen, zu große auf die Bildschirmgröße begrenzt.
- Ein Abschnitt `[account <kürzel>]` pro Konto mit den Feldern aus
  Abschnitt 13, u. a. `address`, `aliases` (weitere Adressen),
  `imap_user` und `smtp_user` (der
  Benutzername ist bei manchen Anbietern nicht die Mailadresse).
- Mehrzeiliges steht nicht in der INI-Datei: Signaturen liegen je Konto
  in `~/.config/kielmail/signatures/<kürzel>.txt`, eigene Kopfzeilen in
  `~/.config/kielmail/headers/<kürzel>.txt` (Abschnitt 13).
- Keine Passwörter (siehe oben).

Beispiel:

```ini
[general]
version = 0.21.0
mode = dark
language =

[account privat]
name = Privat
address = dieter@example.org
imap_server = imap.udag.de
imap_port = 993
imap_user = dieter.login
```

### Mails abrufen

- `mbsync -c ~/.config/kielmail/mbsyncrc <kürzel>`, **ein Konto nach
  dem anderen**. Ein Fehler bei einem Konto hält die anderen nicht auf.
- Der Abruf läuft im Hintergrund (`open |` mit `fileevent`); die
  Oberfläche bleibt bedienbar.
- **Wann:** von Hand mit `F5` bzw. Datei → Mails abrufen (alle Konten),
  einmal beim Programmstart (alle Konten) und je Konto im Intervall aus
  dem Reiter „Allgemein“ (0 = nur von Hand).
- Läuft ein Konto schon oder wartet es bereits, wird es nicht ein
  zweites Mal eingereiht.
- Konten mit ungültigen Werten (`accounts::check`) werden übersprungen;
  sie stehen auch nicht in der erzeugten `mbsyncrc`.
- **Statuszeile:** während des Abrufs „Rufe Mails ab: <Konto> …“,
  danach „Mails abgerufen um <Uhrzeit>“. Schlägt ein Konto fehl, steht
  dort in Rot „Abruf fehlgeschlagen: <Konto>“; ein Klick darauf zeigt
  die Meldung von mbsync (unübersetzt, Abschnitt 10). Kein Dialog, der
  sich von selbst öffnet, auch nicht beim Abruf von Hand.
- Farbe der Fehlermeldung: Schlüssel `error` der Palette (Abschnitt 19).

## 13. Dialog „Konten bearbeiten“

Aufruf: Menü Konten → Konten bearbeiten …

### Aufbau

- Links die **Liste der Konten** (Kontoname, darunter die Adresse),
  darunter Knöpfe `+` (hinzufügen) und `−` (entfernen, mit Rückfrage).
- Rechts die Einstellungen des gewählten Kontos in sieben Reitern
  (`ttk::notebook`).
- Unten: „Verbindung prüfen“ links, „Abbrechen“ und „Speichern“ rechts.
- Der Dialog arbeitet auf einer **eigenen Kopie** der Einstellungen. Bis zum
  „Speichern“ sieht der Rest von KielMail nichts von den Änderungen, und sie
  gelangen nicht in die Datei. „Speichern“ übernimmt nur geänderte Werte.

### Reiter

| Reiter    | Inhalt |
|-----------|--------|
| Allgemein | Kontoname, Absendername, E-Mail-Adresse, weitere Adressen, automatischer Abruf (Intervall in Minuten oder nur von Hand) |
| Server    | IMAP: Server, Port, Sicherheit (SSL/TLS oder STARTTLS), Benutzer. SMTP: dasselbe. Ein gemeinsames Passwort (im Schlüsselbund). Benutzer ist mit der E-Mail-Adresse vorbelegt. |
| Ordner    | Zuordnung der Serverordner zu Gesendet, Entwürfe, Vorlagen, Papierkorb, Archiv, Spam. Auswahllisten mit den Ordnern vom Server; KielMail schlägt eine Zuordnung anhand der Namen vor. |
| Signatur  | Textfeld, eine Signatur pro Konto. Den Trenner `-- ` fügt KielMail selbst ein; er steht nicht im Textfeld. |
| GnuPG     | Schlüssel für dieses Konto, „Standardmäßig signieren“. Reiter nur sichtbar, wenn `gpg` installiert ist. |
| Kontakte  | CardDAV-Adresse, Benutzer, Passwort (im Schlüsselbund, vorbelegt mit dem Passwort des Mailkontos), Abgleich-Intervall. Leer = kein CardDAV. Siehe Abschnitt 14. |
| Kopfzeilen | Textfeld für eigene Kopfzeilen, eine je Zeile im Format `Name: Wert`. Siehe unten „Eigene Kopfzeilen“. |

### Adressen mit Umlaut-Domain

Von Dieter entschieden 28.12.2026: KielMail rechnet Umlaut-Domains vorerst
**nicht** um, `idn2` kommt nicht dazu.

- Adressen wie `info@müller.example` werden in der Schreibweise `xn--…`
  eingegeben: `info@xn--mller-kva.example`. Mit Umlauten im Domainteil lehnt
  KielMail sie ab. Das steht auch in der `README.md` bei den Einschränkungen.
- Die Schreibweise `xn--…` gilt überall, wo eine Adresse stehen kann:
  Kontendialog, weitere Adressen, An, Kopie, Blindkopie, `mailto:`-Links und
  gesammelte Adressen. Auch die Endung darf so geschrieben sein (`.xn--p1ai`).

### Weitere Adressen

- Genau ein Textfeld „Weitere Adressen“ im Reiter „Allgemein“: weitere
  Absenderadressen (Aliase) desselben Kontos, durch Kommas getrennt
  (von Dieter entschieden 16.12.2026). Keine Identitäten, keine Signatur
  und keine Einstellungen je Adresse.
- Gespeichert als `aliases` im Abschnitt des Kontos (Abschnitt 12), so wie
  eingegeben.
- Beim Speichern des Dialogs wird jede Adresse geprüft wie die
  Hauptadresse. Nicht in `accounts::check`: Eine von Hand in die Datei
  geschriebene ungültige Adresse soll nicht den Abruf des Kontos stoppen;
  sie wird nur übergangen. Doppelte und die Hauptadresse selbst werden
  ebenfalls übergangen.
- Gesendet wird weiter über dasselbe Konto (`msmtp -a <kürzel>`). Die
  Kopfzeile `From` **und der Umschlag-Absender** (Envelope-From,
  `msmtp --from=…`) sind der gewählte Alias (von Dieter entschieden
  22.12.2026, vorher blieb es die Hauptadresse). Sonst könnte bei einem Alias
  auf einer anderen Domain die SPF/DMARC-Prüfung beim Empfänger fehlschlagen.
  Meldungen über unzustellbare Mails gehen damit an den Alias. Lehnt der
  Server den Alias als Absender ab, landet die Mail wie bei jedem Fehler in
  den Entwürfen.
- Verwendung: Absenderfeld und Antworten (Abschnitt 8).

### Voreinstellungen für bekannte Anbieter

- Nach Eingabe der E-Mail-Adresse füllt KielMail Server, Ports und
  Sicherheit anhand der Domain aus einer eingebauten Liste aus.
- Die Liste ist eine eigene Datendatei (kein Code), damit sie leicht
  zu pflegen und zu ergänzen ist: `data/providers.conf`, INI-Format wie
  die Einstellungen, je Anbieter mit Quelle und Prüfdatum.
- Einträge: united-domains, Posteo, mailbox.org, GMX, Web.de,
  freenet, IONOS, STRATO, mail.de, Disroot, Murena. Die Daten werden den
  offiziellen Hilfeseiten der Anbieter entnommen.
- Aufgenommen werden nur Anbieter, die mit Adresse und normalem Passwort
  auskommen (höchstens IMAP im Postfach einschalten, `imap_switch`).
- Nicht aufgenommen, weil sie eine Extrabehandlung brauchen: Gmail und
  Outlook.com (OAuth2), T-Online (eigenes Passwort für E-Mail-Programme),
  Fastmail, iCloud, Yahoo (App-Passwort), Zoho Mail (Server je nach
  Rechenzentrum und Tarif), Proton (nur über die lokale Bridge),
  Tuta (kein IMAP). Von Hand lassen sie sich trotzdem einrichten.
- Zusätzlich im Reiter „Server“ eine Auswahlliste **„Anbieter“**. Wird
  die Domain erkannt, ist der Anbieter vorgewählt. Sonst wählt man ihn
  von Hand (nötig z. B. bei united-domains, wo jeder Kunde seine eigene
  Domain hat) oder nimmt „Anderer“.
- Erkannt wird erst, wenn die Adresse fertig ist (Feld verlassen), nicht beim
  Tippen. Von Hand eingetragene Server überschreibt die Erkennung nicht, nur
  die Auswahl in der Liste.
- Unbekannte Domain und „Anderer“: Felder bleiben leer, Eingabe von Hand.
- Vorbelegte Werte bleiben jederzeit änderbar.

### Eigene Kopfzeilen

- Je Konto beliebige zusätzliche Kopfzeilen, z. B.
  `X-PGP-Key: https://keys.openpgp.org/vks/v1/by-fingerprint/…` oder
  `OpenPGP: url=…`. Kein Zwang zu `X-`.
- Bedienung: Textfeld im Reiter „Kopfzeilen“, eine Kopfzeile je Zeile
  im Format `Name: Wert`. Leere Zeilen werden übergangen. Verworfen:
  Tabelle mit `+`/`−` (mehr Code, kein Gewinn).
- Ablage: `~/.config/kielmail/headers/<kürzel>.txt`, wie die Signatur
  (Mehrzeiliges steht nicht in der INI-Datei).
- Prüfung beim Speichern des Dialogs; bei einem Fehler eine Meldung mit
  der Zeilennummer, der Dialog bleibt offen:
  - Name nur aus `A–Z a–z 0–9 -`, danach ein `:`, Wert nicht leer.
  - **Gesperrt** sind Kopfzeilen, die KielMail selbst setzt: `From`,
    `To`, `Cc`, `Bcc`, `Subject`, `Date`, `Message-ID`, `In-Reply-To`,
    `References`, `User-Agent`, `MIME-Version`, `X-KielMail-Sign` und alles, was mit
    `Content-` beginnt (Groß-/Kleinschreibung egal).
- Werte mit Nicht-ASCII-Zeichen werden nach RFC 2047 kodiert.
- Die Kopfzeilen stehen in jeder Mail, die `outgoing::build` baut: gesendete
  Mails (auch die Kopie in „Gesendet“), Entwürfe und Vorlagen. Beim Senden
  eines Entwurfs wird der Kopf neu aus dem Konto gebaut; nichts doppelt sich.
- Bei verschlüsselten Mails stehen sie im äußeren, unverschlüsselten Kopf.

### Konto entfernen

- Knopf `−` fragt nach. In der Rückfrage ein Häkchen „Lokale Mails
  ebenfalls löschen“, standardmäßig **aus**.
- Das Passwort wird aus dem Schlüsselbund gelöscht, die Signaturdatei
  und die Datei der eigenen Kopfzeilen ebenfalls. Auf dem Server bleibt alles unverändert.
- Benutzt ein anderes Konto dieselbe Adresse, bleibt das Passwort.
- **Reihenfolge beim Speichern:** erst Passwörter und Einstellungsdatei
  schreiben, dann löschen. Schlägt das Schreiben fehl, bleibt alles beim Alten
  und der Dialog offen.

### Anderer Server oder anderes Postfach

Von Dieter entschieden 28.12.2026. Ändern sich beim Speichern der IMAP-Server
oder der IMAP-Benutzer eines Kontos, das schon lokale Ordner hat, fragt KielMail
nach, denn mbsync darf den alten Stand nie mit einem fremden Postfach abgleichen:

- **Dasselbe Postfach** mit neuer Serveradresse: Alles bleibt, wie es ist.
- **Ein anderes Postfach:** Der alte lokale Ordner wird umbenannt und bleibt
  erhalten (`<kürzel>.old-<datum>`, der Punkt schließt Verwechslungen mit einem
  Kürzel aus), für das neue Postfach entsteht ein neuer, leerer Ordner. KielMail
  zeigt die alten Mails nicht mehr an, nennt in der Frage aber den Ordner.
- **Abbrechen** führt zurück in den Dialog, gespeichert wird nichts.
- Dieselbe Frage kommt, wenn ein **neu angelegtes Konto** noch lokale Mails eines
  entfernten Kontos vorfindet (gleicher Name, Mails damals behalten).
- KielMail löscht dabei **nie** automatisch Mails.
- Läuft für das Konto gerade ein Abruf, wird weder umbenannt noch werden (beim
  Entfernen eines Kontos) lokale Mails gelöscht: KielMail bittet, es gleich noch
  einmal zu versuchen, und der Dialog bleibt offen.

### Verbindung prüfen

- „Abbrechen“ beendet eine laufende Prüfung, ebenso das Beenden von KielMail.
  Der vorübergehende Eintrag im Schlüsselbund und die Dateien der Prüfung
  werden in jedem Fall entfernt, auch nach einem Fehler.
- IMAP: `mbsync --list` mit einer vorläufigen Konfiguration. Prüft
  Server, Verschlüsselung und Anmeldung und liefert die Ordnerliste
  für den Reiter „Ordner“.
- SMTP: `msmtp --serverinfo` prüft Verbindung und Verschlüsselung,
  **nicht** die Anmeldung (geprüft 20.11.2026: Erfolg auch mit falschem
  Passwort). Deshalb gibt es den Knopf **„Testmail an mich senden“**.
  Das Passwort selbst prüft schon die IMAP-Anmeldung (gemeinsames
  Passwort).
- Das noch nicht gespeicherte Passwort liegt für die Prüfung kurz unter
  einem eigenen Eintrag `check:<adresse>` im Schlüsselbund und wird
  danach gelöscht; es landet nie in einer Datei.
- Nach erfolgreicher IMAP-Prüfung schlägt KielMail im Reiter „Ordner“
  eine Zuordnung nach den Ordnernamen vor (z. B. `Sent`, `Gesendet` →
  Gesendet; `Junk` → Spam). Bereits gewählte Ordner bleiben.
- Bei Anbietern mit `imap_switch = yes` (GMX, WEB.DE) erscheint bei
  fehlgeschlagener IMAP-Prüfung der Hinweis, IMAP im Postfach
  einzuschalten.
- Fehlermeldungen der Werkzeuge werden im Dialog angezeigt, nicht
  verschluckt.

## 14. Kontakte und Adressvervollständigung

KielMail hat **kein Adressbuch** zum Anzeigen und Bearbeiten. Es gibt
nur eine Vervollständigung bei der Eingabe von Adressen, wie bei Mutt.

### Quellen

1. **CardDAV-Adressbuch** (falls im Reiter „Kontakte“ eingerichtet):
   vdirsyncer gleicht es mit lokalen vCard-Dateien ab. Gesucht wird in
   dieser lokalen Kopie, nicht live auf dem Server (schnell, funktioniert
   auch offline): `khard email --parsable` liefert alle Adressen, KielMail
   filtert selbst. Die Eingabe wird so nie zum Argument eines Befehls.
   Eine neue Adresse mit `http://` wird beim Speichern erst nach Rückfrage
   angenommen, weil das Passwort sonst lesbar über das Netz ginge. Für den
   eigenen Rechner (`localhost`) wird nicht gefragt.
2. **Gesammelte Adressen:** Bei **jedem Versand** trägt KielMail die
   Empfänger aus An und Kopie in eine Textdatei ein
   (`~/.local/share/kielmail/adressen.txt`, eine Zeile `Name <adresse>`),
   sofern sie nicht im CardDAV-Adressbuch stehen. Absender eingehender
   Mails werden **nicht** gesammelt (sonst landet jeder Newsletter darin).
   Das CardDAV-Adressbuch wird von KielMail nie verändert.
   **Erstbefüllung:** Beim ersten Einrichten eines Kontos geht KielMail
   nach dem ersten Abruf einmalig den Gesendet-Ordner durch und übernimmt
   alle Empfänger (An, Kopie) nach denselben Regeln. Das gilt auch für
   Konten, die es schon gab, als die Sammlung dazukam. Blindkopien werden
   nie gesammelt.

### Bedienung

- Teil von Name oder Adresse tippen, dann **Tab**.
- Genau ein Treffer: wird sofort eingesetzt.
- Mehrere Treffer: kleine Liste unter dem Feld, Auswahl mit Pfeiltasten
  (oder weiter mit Tab) und Enter oder per Klick, Escape bricht ab.
  Weitertippen schließt die Liste.
- Kein Treffer, leere Eingabe oder schon ein fertiger Eintrag: Tab
  springt wie gewohnt ins nächste Feld.
- Nach dem Einsetzen am Feldende folgt `, ` für den nächsten Empfänger.
- Reihenfolge: zuerst Treffer aus dem Adressbuch, dann gesammelte
  Adressen, jeweils die zuletzt verwendeten zuerst. Dafür merkt sich
  `~/.local/share/kielmail/zuletzt.txt` die zuletzt angeschriebenen
  Adressen (An und Kopie), auch die aus dem Adressbuch.
- Suche ohne Unterscheidung von Groß- und Kleinschreibung, in Name
  und Adresse.

### Konfiguration

Wie bei isync und msmtp (Abschnitt 12): KielMail erzeugt eigene Dateien
`~/.config/kielmail/vdirsyncer` und `~/.config/kielmail/khard.conf` und
ruft die Werkzeuge mit `vdirsyncer -c …` bzw. `khard -c …` auf.
Das Passwort holt vdirsyncer per Befehl aus dem Schlüsselbund
(`password.fetch = ["command", "secret-tool", "lookup", …]`).
Vorhandene Konfigurationen des Nutzers werden nicht angefasst.

### Abgleich

- Pro Konto mit CardDAV-Adresse läuft im Hintergrund `vdirsyncer discover`
  und danach `vdirsyncer sync`: beim Start, im eingestellten Intervall,
  nach einer geänderten Adresse und über Konten → Kontakte abgleichen.
- **Der Server wird nur gelesen** (`read_only = true`). Alle Adressbücher
  des Servers landen als Kopie in `~/.local/share/kielmail/kontakte/<kürzel>/`.
- Wird ein Adressbuch auf dem Server geleert, folgt die Kopie
  (`--force-delete` wirkt wegen `read_only` nur auf die Kopie).
- Ändert sich die Adresse oder wird sie entfernt, löscht KielMail die alte
  Kopie. Das gilt auch beim Entfernen des Kontos.
- Fehlt ein eigener CardDAV-Benutzer, gilt der IMAP-Benutzer.
- Ist das CardDAV-Passwort dasselbe wie das des Mailkontos, folgt es ihm, wenn
  man das Mailpasswort ändert.
- Fehler erscheinen rot in der Statuszeile, ein Klick zeigt die Details.
  Ein erfolgreicher Abgleich meldet sich nur, wenn er von Hand gestartet wurde.

## 15. Tastaturbedienung

Wie bei Mutt. Einzeltasten wirken **nur**, wenn der Fokus in der Liste
der Unterhaltungen oder in der Kartenansicht liegt, nie in Eingabe-
feldern oder im Editor. Die `Strg`-Kürzel aus den Menüs (Abschnitt 11)
gelten zusätzlich überall. Die Belegung soll später leicht änderbar
sein (eine zentrale Tabelle im Code, keine verstreuten `bind`-Befehle).
Nach einem Mausklick auf einen Ordner in der linken Spalte geht der Fokus
in die Liste der Unterhaltungen (wie nach `c`), damit die Einzeltasten
sofort wirken. Ein Klick auf das Dreieck zum Auf- und Zuklappen ändert
den Fokus nicht.

| Taste            | Funktion                                   |
|------------------|--------------------------------------------|
| `j` / `k`, Pfeile | nächste / vorige Unterhaltung             |
| `Enter`          | Unterhaltung öffnen                        |
| `Leertaste`      | im Lesebereich weiterblättern              |
| `Tab`            | nächste ungelesene Unterhaltung            |
| `c`              | Ordner wechseln (Dialog wie „Verschieben“, aktuelles Konto) |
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

Einzeltasten zählen **nur ohne `Strg` und `Alt`**. `Strg+A` markiert also
Text und archiviert nicht, `Strg+C` kopiert und wechselt nicht den Ordner.

Die **Übersicht** (`?`, Hilfe → Tastenkürzel) ist ein kleines Fenster mit
allen Kürzeln in Gruppen. Die Tasten darin stammen aus der zentralen Tabelle,
können also nicht von der echten Belegung abweichen. `?`, `Escape` oder
`Enter` schließen es.

In allen Dialogen gilt: Hat ein Knopf den Fokus, drückt `Enter` genau diesen
Knopf, auch „Abbrechen“. Sonst gilt `Enter` für den Hauptknopf des Dialogs.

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
  mbsync-Konfiguration `Create Both`, `Remove Both` und `Expunge Both`.
- **Rückfrage nur bei der Taste `a`**, denn sie trifft man leicht aus
  Versehen: „Ausgewählte Unterhaltung archivieren?“, bei Mehrfachauswahl
  mit der Anzahl. Voreinstellung „Nein“. Menü und Knopf archivieren ohne
  Rückfrage. Danach verschwindet die Mail sofort aus der Liste.
- **In der Liste** (mittlere Spalte) archiviert `a` die **ganze
  Unterhaltung**: alle ihre Mails im aktuellen Ordner, jede in den
  Jahresordner ihres eigenen Datums. Eigene Antworten bleiben im
  Gesendet-Ordner.
- **Einzelne Mails** archiviert man in der Kartenansicht über „Mehr“
  an der jeweiligen Karte.

> **Stolperfalle mbsync:** Dateinamen im Maildir enthalten die UID der
> Mail auf dem Server (`,U=1234`). Beim Verschieben in einen anderen
> Ordner muss dieser Teil aus dem Dateinamen **entfernt** werden, sonst
> gerät der Abgleich durcheinander. Gilt für jedes Verschieben, nicht
> nur fürs Archivieren.

## 17. Mittlere Spalte: Liste der Unterhaltungen

### Einträge

Jeder Eintrag ist eine **Unterhaltung**, dreizeilig wie bei Geary:

1. Beteiligte (der Nutzer selbst als „ich“), Zahl der Mails;
   rechts das Datum der neuesten Mail
2. Betreff; rechts Symbole für Stern, Anhang, Signatur, Verschlüsselung
3. Anfang des Textes der neuesten Mail (grau, eine Zeile)

- **Ungelesen:** blauer Punkt links und fette Schrift (Zeilen 1 und 2).
- **Sortierung:** Unterhaltung mit der neuesten Mail oben.
- Datum: heute nur Uhrzeit, gestern „gestern“, in der laufenden Woche
  der Wochentag, sonst das Datum (alles über `msgcat`/`clock format`).

### Bündeln zu Unterhaltungen

- Mit `mthread` aus mblaze (Kopfzeilen `References` und
  `In-Reply-To`), nicht selbst programmiert.
- **Eigene Antworten gehören dazu:** Für das Bündeln werden der
  aktuelle Ordner **und** der Gesendet-Ordner des Kontos gemeinsam
  ausgewertet. Angezeigt werden nur Unterhaltungen, die mindestens eine
  Mail im aktuellen Ordner haben. In der Kartenansicht erscheinen die
  eigenen Antworten an ihrer zeitlichen Stelle.
- Aktionen auf eine Unterhaltung (archivieren, löschen, verschieben)
  betreffen nur die Mails im aktuellen Ordner. Eigene Antworten bleiben
  im Gesendet-Ordner.

### Aktionen auf Mails

- **Löschen** (`d`, `Entf`): in den Papierkorb. **Im Papierkorb selbst**
  endgültig, nach einer Rückfrage.
- **Danach** ist die nächste Unterhaltung darunter ausgewählt, am Ende
  der Liste die darüber.
- **`N`** (gelesen/ungelesen): Ist etwas ungelesen, wird alles gelesen;
  sonst wird die neueste Mail ungelesen. **`F`** (Stern): Hat eine Mail
  einen Stern, verlieren alle ihn; sonst bekommt die neueste einen.
  Jeweils nur Mails im aktuellen Ordner (wie Geary).
- **Server:** 5 Sekunden nach der letzten Aktion ruft KielMail das Konto
  ab; mehrere Aktionen hintereinander landen so in einem Abruf.
- Läuft gerade ein Abruf des Kontos, wartet die Aktion, bis er fertig
  ist (mbsync und KielMail verschieben nie gleichzeitig Dateien). Wer in
  der Zwischenzeit etwas anderes auswählt oder anzeigt, behält das: Die
  Aktion wählt danach nichts aus und markiert nichts als gelesen. Beim
  **Beenden** bricht KielMail den Abruf ab und führt wartende Aktionen
  noch aus. Sonst wäre z. B. der Entwurf einer gesendeten Mail beim
  nächsten Start wieder da. mbsync führt ein Journal, der nächste Abruf
  macht dort weiter.
- Flags setzt `mflag` (mblaze); Mails in `new/` verschiebt vorher `minc`
  nach `cur/`.
- **Rechtsklick auf eine Unterhaltung** wählt sie aus und öffnet ein
  Kontextmenü: Archivieren, Löschen, Verschieben nach …, Als gelesen /
  Als ungelesen markieren, Stern setzen / Stern entfernen (je nach
  Zustand). Dieselben Aktionen wie Tasten, Menü und Werkzeugleiste.
  Antworten und Weiterleiten kommen mit dem Schreibfenster dazu.
- **Verschieben nach …** (`s`, Menü): Dialog mit Suchfeld und Liste der
  Ordner **desselben Kontos** (nicht zwischen Konten). Namen wie in der
  linken Spalte, Unterordner als `Vereine/Segeln`; der aktuelle Ordner
  fehlt. Tippen filtert (ohne Groß-/Kleinschreibung, ä = a),
  Pfeiltasten wählen, `Enter` verschiebt, `Esc` bricht ab.

### Mehrfachauswahl

- **`Strg+Klick`** nimmt eine Unterhaltung in die Auswahl auf oder heraus,
  **`Umschalt+Klick`** wählt alle zwischen dem letzten Klick und diesem.
  Ein normaler Klick, `j`/`k` oder `Escape` beenden die Mehrfachauswahl.
- Rechts steht dann nur, wie viele Unterhaltungen ausgewählt sind. Dadurch
  wird **nichts als gelesen markiert**.
- Archivieren, Löschen, Verschieben, Gelesen und Stern wirken auf alle
  ausgewählten, nach denselben Regeln wie bei einer einzelnen. Antworten und
  Weiterleiten sind währenddessen gesperrt.
- **Gelesen / Stern:** Ist in der Auswahl etwas ungelesen (bzw. mit Stern),
  werden alle gelesen (bzw. verlieren den Stern). Sonst wird in jeder
  Unterhaltung die neueste Mail ungelesen (bzw. bekommt einen Stern). Die
  Auswahl bleibt danach bestehen.
- Nach Archivieren, Löschen oder Verschieben ist **nichts ausgewählt**, damit
  nicht versehentlich eine weitere Mail als gelesen gilt.
- Rechtsklick auf eine ausgewählte Unterhaltung: Menü für die ganze Auswahl.

### Umsetzung

- `ttk::treeview` zeigt pro Eintrag nur eine Zeile. Die Liste ist
  deshalb, wie die Kartenansicht, ein **`text`-Widget**: jeder Eintrag
  ein Bereich mit Tags.
- Auswahl, Hervorhebung, Klick und Tastatur (`j`/`k`, Pfeile, `Tab`,
  `Enter`) werden selbst programmiert. Die gewählte Unterhaltung wird
  beim Blättern immer sichtbar gehalten (`see`).
- Verworfen: einzeilige Tabelle (Absender | Betreff | Datum) mit
  `ttk::treeview`. Robuster, aber nicht das gewünschte Geary-Bild.

### Laden

- `mthread -r` bündelt die Mails des Ordners **und** des
  Gesendet-Ordners (beide als gewöhnliche Eingabe), `mscan` liefert Datum,
  Flags, Absender und Betreff (eine Zeile pro Mail; Aufruf mit großem
  `COLUMNS`, sonst kürzt mscan auf Terminalbreite). Beide werden einzeln
  aufgerufen, die Ausgabe von mthread geht als Eingabe an mscan.
- Gleich nach mthread fallen die Unterhaltungen weg, die keine Mail im
  aktuellen Ordner haben. So laufen mscan und mpick nicht über den
  ganzen Gesendet-Ordner.
- Der angezeigte Ordner steht in der Eingabe **zuletzt**: Eine Mail an sich
  selbst liegt mit derselben Message-ID auch in Gesendet, und mthread behält
  nur die zuletzt gelesene. Sonst fehlte sie im Posteingang.
- **Nicht** `mthread -S <Gesendet>`: mblaze 1.1 lässt so hinzugenommene
  Mails weg, wenn sie direkt auf die erste Mail antworten und selbst
  noch keine Antwort haben. Die eigenen Antworten auf eine neue Mail
  fehlten dann in der Unterhaltung.
- **Eigene Mails** erkennt mscan an den Adressen im Profil (siehe
  unten) und zeigt dann `TO:<Empfänger>`. In der Liste steht für sie
  „ich“; im Gesendet-Ordner selbst stehen stattdessen die Empfänger.
- **Beteiligte:** die Absender der Unterhaltung, jeder einmal, in der
  Reihenfolge ihrer ersten Mail.
- **Betreff:** der der ersten Mail, ohne `Re:`/`Fwd:` (mscan `%S`).
- **Zahl der Mails:** alle Mails der Unterhaltung, auch eigene Antworten
  aus dem Gesendet-Ordner; nur angezeigt, wenn mehr als eine.
- **Ungelesen / Stern:** wenn eine ihrer Mails ungelesen bzw. markiert ist.
- **Anhang / Signatur / Verschlüsselung:** wenn eine ihrer Mails als
  äußeren `Content-Type` `multipart/mixed`, `multipart/signed` bzw.
  `multipart/encrypted` hat; ermittelt mit je einem Aufruf von `mpick`.
  Einfach und fast immer richtig (ein signierter Anhang zählt nur als
  Signatur).
- **Symbole** (Tabler, 14 Pixel): Stern `star` (gefüllt) gelb wie
  Entwürfe (`#B07A12` / `#E8C060`); Anhang `paperclip`, Signatur
  `signature`, Verschlüsselung `lock` grau wie das Datum
  (`#6E7378` / `#9C9EA0`).
- **Menge:** Zuerst die **neuesten 200** Unterhaltungen; am Ende der
  Liste lädt „Ältere Unterhaltungen anzeigen“ die nächsten 200. Für
  ältere Mails ist die Suche gedacht.
- **Vorschau:** `mshow -n -N -h ''` auf die neueste Mail, die erste
  Textzeile ohne Zitate (`>`). Reine HTML-Mails wandelt mshow über die
  Filterdatei mit `w3m -dump` in Text um. Die Zeile „no filter or
  default handler“, die mshow für Anhänge schreibt, wird übergangen;
  verschlüsselte Mails haben daher keine Vorschau.
- **Startordner:** beim Programmstart der Posteingang des ersten Kontos.

### Eigenes mblaze-Verzeichnis

- KielMail setzt `MBLAZE=~/.config/kielmail/mblaze`, damit mblaze die
  Einstellungen des Nutzers in `~/.mblaze` (z. B. von Mutt) weder liest
  noch verändert (wie bei den anderen Werkzeugen, Abschnitt 12).
- Darin, von KielMail bei jedem Start neu erzeugt:
  - `profile`: `Local-Mailbox` (erste Adresse) und `Alternate-Mailboxes`
    mit den Adressen **aller** Konten (für „ich“). mscan erkennt eigene
    Mails nur an `Alternate-Mailboxes` (getestet).
  - `filter`: `text/html: w3m -dump -I "${PIPE_CHARSET:-UTF-8}" …` für
    Vorschau und Kartenansicht (mshow nennt den Zeichensatz des Teils in
    `PIPE_CHARSET`; ohne `-I` fehlen bei ISO-8859-1 die Umlaute),
    `text/plain: mflow …` für `format=flowed`.
  - `unindent.awk`: Kopie von `data/unindent.awk`; der Filter schickt die
    Ausgabe von w3m hindurch (große Lücken kürzen, Abschnitt 5).
  - `seq`: leer (mblaze erwartet die Datei).

## 18. Linke Spalte: Konten und Ordner

### Aufbau

- **Pro Konto ein Abschnitt** (Kontoname fett, die Adresse als Tooltip;
  eine Zeile im `ttk::treeview` kann nur eine Schrift), einklappbar. Zugeklappt steht neben dem Kontonamen die Zahl der
  ungelesenen Mails im Posteingang.
- **Standardordner zuerst**, immer in dieser Reihenfolge:
  Posteingang, Entwürfe, Vorlagen, Gesendet, Archiv, Spam, Papierkorb.
  Angezeigt werden die übersetzten Namen (`msgcat`), unabhängig vom
  Namen auf dem Server (z. B. `INBOX.Archives` → „Archiv“).
- **Archiv** ist einklappbar, darunter die Jahresordner, neuestes
  Jahr oben.
- **Eigene Ordner** danach alphabetisch, Unterordner eingerückt.
- **Präfix `INBOX` weglassen:** Viele Server (z. B. Dovecot mit `.`)
  legen alle Ordner unter `INBOX` an (`INBOX.Vereine.Segeln`). Diese
  erscheinen als eigene Ordner auf oberster Ebene (`Vereine` → `Segeln`);
  der Posteingang selbst ist nicht aufklappbar.
- **Welcher Ordner welche Rolle hat** (Entwürfe, Gesendet, …), steht im
  Reiter „Ordner“ des Kontos. Ist dort nichts eingetragen, gilt der
  Vorschlag nach dem Namen wie im Dialog (Abschnitt 13).
- Unterordner eines anderen Standardordners (z. B. `Sent/2025`) stehen
  eingerückt unter diesem. Fehlt ein Zwischenordner lokal, wird er
  trotzdem als Zeile angezeigt.
- Grundlage ist der lokale Maildir-Baum (`~/.local/share/kielmail/mail/<kürzel>/`):
  jeder Ordner mit einem Unterordner `cur`. Die Namen liefert mbsync
  bereits in UTF-8 und mit `/` als Trennzeichen.
- Aufgeklappt beim Start: alle Konten; Archiv zugeklappt. Nach einem
  Abruf wird die Liste neu aufgebaut; Auf-/Zugeklapptes und die Auswahl
  bleiben erhalten.
- **Kein gemeinsamer Posteingang** („Alle Posteingänge“) über mehrere
  Konten. Bewusst weggelassen.

### Zähler

| Ordner                        | Zähler                              |
|-------------------------------|-------------------------------------|
| Posteingang, Spam, eigene     | ungelesene Mails, fett (nur wenn > 0) |
| Entwürfe                      | Gesamtzahl, normale Schrift         |
| Vorlagen, Gesendet, Archiv, Papierkorb | keiner                     |

- Ordnername fett, solange er ungelesene Mails enthält.
- Gezählt wird mit mblaze; aktualisiert nach jedem Abruf und jeder Aktion.
  Ein Aufruf `mlist -i <ordner> …` pro Konto liefert für jeden Ordner
  ungelesene und gesamte Mails.
- Entwürfe nicht grau: `ttk::treeview` kann in Tk 8.6 nur ganze Zeilen
  einfärben, nicht einzelne Spalten. Die normale Schrift unterscheidet
  die Zahl genug von den fetten Ungelesenen.
- Jahresordner im Archiv haben wie das Archiv keinen Zähler.
- Der Zähler neben dem Kontonamen erscheint nur, solange das Konto
  zugeklappt ist.

### Speicherbelegung

- **Kleiner farbiger Punkt links vor dem Kontonamen** (eine Zeile im
  `ttk::treeview` kann ihr Bild nur links vom Text zeigen).
- Farben nach der Belegung: unter 70 % grün, 70 bis 89 % gelb, ab 90 %
  rot. Die Prozentzahl wird abgerundet.
- Der **Tooltip** der Kontozeile nennt unter der Adresse die Belegung,
  z. B. „Speicher: 73 % belegt (1495 von 2048 MB)“.
- Die Werte liefert der Server (IMAP-Erweiterung `QUOTA`, Befehl
  `GETQUOTAROOT INBOX`). Abgefragt wird mit `curl` im Hintergrund, nach
  jedem erfolgreichen Abruf des Kontos. Das Passwort geht über die
  Standardeingabe an `curl`, nie als Argument.
- **Limit und Belegung kommen immer vom Server.** Ein Feld zum Eintragen
  gibt es bewusst nicht: Ohne Meldung des Servers fehlt ohnehin die
  Belegung, ein eingetragenes Limit hätte dann keine Wirkung.
- **Keine Daten** (Server ohne `QUOTA`, Abfrage fehlgeschlagen, `curl`
  fehlt): kein Punkt, sonst keine Einschränkung. Der Name bleibt an
  derselben Stelle, das Bild ist dann durchsichtig.

### Rechtsklick auf einen Ordner

- Neuer Ordner
- Umbenennen (nur eigene Ordner)
- Löschen (nur eigene Ordner, mit Rückfrage)
- Alle als gelesen markieren

Rechtsklick auf den Kontonamen bietet nur „Neuer Ordner“.
Rechtsklick auf den Papierkorb bietet zusätzlich **„Papierkorb leeren“**,
auf Spam **„Spam leeren“**: endgültig, nach einer Rückfrage mit der Zahl
der Mails.

- **Eigene Ordner** sind alle außer den sechs Standardordnern, also
  auch die Jahresordner im Archiv.
- **Neuer Ordner** entsteht unter dem angeklickten Ordner; beim
  Kontonamen auf oberster Ebene. Liegen die Standardordner des Kontos
  unter `INBOX` (Dovecot), heißt er dort `INBOX/<Name>`.
- **Namen:** nicht leer, ohne `/` und `.` (Trennzeichen auf dem
  Server), nicht mit `.` beginnend, nicht schon vorhanden.
- **Umbenennen und Löschen nur bei Ordnern ohne Unterordner**; sonst
  sind die Einträge ausgegraut.
- **Löschen:** Die Mails kommen in den Papierkorb des Kontos, danach
  wird der leere Ordner gelöscht. Die Rückfrage nennt die Zahl der
  Mails. Ohne Papierkorb-Ordner geht Löschen nur bei leeren Ordnern.
- Während eines Abrufs dieses Kontos sind die Aktionen gesperrt
  (Hinweis), damit mbsync und KielMail nicht gleichzeitig Dateien
  verschieben.

**Umsetzung mit mbsync** (es kann Ordner anlegen und leere löschen,
aber nicht umbenennen):

- Neuer Ordner: lokal anlegen (`cur`, `new`, `tmp`), dann das Konto
  abrufen; `Create Both` legt ihn auf dem Server an.
- Löschen: Mails verschieben (`,U=` aus dem Dateinamen entfernen,
  Abschnitt 16), Konto abrufen (Server-Ordner wird leer), dann lokal
  `cur/` entfernen und noch einmal abrufen: `Remove Both` löscht den
  leeren Ordner auf dem Server, danach räumt KielMail den lokalen
  Rest weg.
- Umbenennen: neuen Ordner anlegen, Mails hinein verschieben, alten
  Ordner wie oben löschen. Die Mails werden dabei neu hochgeladen.
- Alle als gelesen: `mflag -S` (mblaze) für die ungelesenen Mails aus
  `mlist -s`, dann Konto abrufen, damit der Server es übernimmt.

### Symbole und Farben

- Symbolsatz: **Tabler Icons** (MIT-Lizenz), als PNG mitgeliefert.
- Jede Farbvariante ist eine eigene Datei (Tk 8.6 kann PNGs nicht
  umfärben). Erzeugt per Skript aus den SVGs, wie beim Logo.
- Die Ordnersymbole haben rechts 4 Pixel durchsichtigen Rand als
  Abstand zum Namen (`ttk::treeview` in Tk 8.6 hat dafür keine Option).
- Alle Symbole farbig:

| Ordner              | Tabler-Symbol   | Hell      | Dunkel    |
|---------------------|-----------------|-----------|-----------|
| Posteingang         | `inbox`         | `#1F5FA8` | `#7FB2E8` |
| Entwürfe            | `file-pencil`   | `#B07A12` | `#E8C060` |
| Vorlagen            | `files`         | `#B07A12` | `#E8C060` |
| Gesendet            | `send`          | `#2E7D4F` | `#7CC79A` |
| Archiv, Jahresordner| `archive`, `folder` | `#A0522D` | `#E0A070` |
| Spam                | `alert-octagon` | `#B03A3A` | `#EC8A8A` |
| Papierkorb          | `trash`         | `#747A80` | `#A3A7AB` |
| Eigene Ordner       | `folder`        | `#7A3E9D` | `#C39BE0` |

### Umsetzung

- `ttk::treeview` (eine Zeile pro Eintrag, Einrückung eingebaut).

## 19. Theme und Farbpalette der Oberfläche

**Eigenes ttk-Theme auf Basis von `clam`**, kein fertiges Theme
(Sun Valley, Azure, Forest wurden verworfen: Windows-Optik, bildbasiert
und schwer an unsere Farben anzupassen, kaum noch gepflegt).

- Datei: `lib/theme.tcl` (freigegebener Prototyp). Demo:
  `tests/themetest.tcl`.
- Schnittstelle:
  - `theme::init <bilderordner>` – einmal beim Start
  - `theme::apply light|dark` – schaltet alles um (ttk-Stile, Menüs,
    Bilder, registrierte Text-Widgets)
  - `theme::register_text <w> ?schlüssel?` – Text-Widgets, die der
    Palette folgen; Hintergrund `field` (Vorgabe) oder z. B. `bg` für
    die Liste der Unterhaltungen
  - `theme::on_change <script>` – eigener Code nach dem Umschalten
    (z. B. Tag-Farben in Liste und Kartenansicht)
  - `theme::color <schlüssel>` – Farbe der aktuellen Palette
- Bilder heißen `img::<name>`; beim Umschalten wird nur der Inhalt neu
  geladen, die Widgets behalten ihre Bildnamen.
- Bildlaufleisten schmal und ohne Pfeile; Werkzeugleisten-Knöpfe
  (`Toolbutton`) erst beim Überfahren mit der Maus sichtbar.
- Karten in der Kartenansicht sind heller als ihr Hintergrund
  (`canvas`), in beiden Modi.

### Stil (angelehnt an Sublime Merge)

- **Kühles Blaugrau** in beiden Modi, keine warmen Beigetöne.
- **Drei Helligkeitsstufen**, in beiden Modi in derselben Reihenfolge:
  `panel` (Werkzeugleiste, inaktive Reiter) ist am dunkelsten, `bg`
  (Fenster, linke und mittlere Spalte) liegt in der Mitte, `field`
  (Mailtext, Karten, Eingabefelder) hebt sich am stärksten ab.
  Im dunklen Modus heißt „abheben“: heller und bläulicher.
- **Kaum Linien:** Bereiche werden durch Farbstufen getrennt, nicht durch
  Rahmen. Die Trenner zwischen den Spalten haben die Farbe `bg`.
  `border` nur dort, wo eine Fläche sonst nicht erkennbar wäre
  (z. B. Eingabefeld auf gleichfarbigem Grund).
- **Reiter:** Der aktive Reiter hat die Farbe des Bereichs darunter und
  geht nahtlos in ihn über; inaktive Reiter haben die Farbe `panel`.
  Keine Rahmen um Reiter.
- **Knöpfe flach und gefüllt** (Farbe `button`), ohne 3D-Rand.
  Werkzeugleisten-Knöpfe bleiben unsichtbar bis zum Überfahren (`hover`).
- **Auswahl** in Listen: ganze Zeile in `selbg`.
- Menüleiste und Statuszeile gehören zum Rahmen: Farbe `panel`.
  Aufklappmenüs, Tooltips und Vervollständigung: `field`.

### Palette

| Schlüssel | Bedeutung                        | Hell      | Dunkel    |
|-----------|----------------------------------|-----------|-----------|
| `panel`   | Werkzeugleiste, inaktive Reiter  | `#C7CCD1` | `#1E2124` |
| `bg`      | Fensterhintergrund, Spalten      | `#EBEDEF` | `#2C3035` |
| `field`   | Eingabefelder, Mailtext, Karten  | `#F9FAFA` | `#343D46` |
| `canvas`  | Hintergrund hinter den Karten    | `#EBEDEF` | `#2C3035` |
| `button`  | flache Knöpfe                    | `#DDE0E3` | `#3F4A55` |
| `fg`      | Text                             | `#1E2124` | `#DCDDDC` |
| `muted`   | Nebentext (Datum, Vorschau)      | `#6E7378` | `#9C9EA0` |
| `border`  | Linien, Rahmen (selten)          | `#C7CCD1` | `#3C4044` |
| `accent`  | Fokus, Ungelesen-Punkt, Schalter | `#1F5FA8` | `#6FA7DC` |
| `selbg`   | Auswahl Hintergrund              | `#D1E1EF` | `#3F4A55` |
| `selfg`   | Auswahl Text                     | `#1E2124` | `#DCDDDC` |
| `hover`   | Maus über Knopf                  | `#D1D5D9` | `#46525E` |
| `pressed` | Knopf gedrückt                   | `#BCC2C8` | `#4C5966` |
| `disfg`   | deaktivierter Text               | `#A3A8AD` | `#6A6F75` |
| `trough`  | Rinne (Bildlauf)                 | `#EBEDEF` | `#2C3035` |
| `thumb`   | Schieber (Bildlauf)              | `#C3C8CD` | `#4A5058` |
| `error`   | Fehlermeldungen (Statuszeile)    | `#B03A3A` | `#EC8A8A` |
| `good`    | Abzeichen „Signatur gültig“      | `#2E7D4F` | `#7CC79A` |
| `warn`    | Abzeichen „nicht bestätigt“, „Schlüssel fehlt“ | `#B07A12` | `#E8C060` |

Kontrast geprüft: Text und Nebentext haben auf `field`, `bg` und `selbg`
mindestens 3:1, Zitatfarben auf `field` mindestens 4,5:1. Deshalb ist
`selbg` bewusst zurückhaltend gewählt.

Mailtext, Zitate und Signatur: Abschnitt 7. Ordnersymbole: Abschnitt 18.

### Bilder

- `tools/bilder-erzeugen.py` erzeugt alle PNGs (Tabler-Symbole in den
  Farben beider Modi, Schalterbilder) aus den SVGs von Tabler Icons.
- Dateinamen: `<name>-light.png` / `<name>-dark.png` (siehe Abschnitt 21).
  Ausnahme: die Tray-Symbole `tray.png` und `tray-new.png` (mit Punkt)
  gibt es nur einmal, sie sind immer hell (Abschnitt 22, „Start im Tray“).
- Der Lizenztext der Tabler Icons (MIT) liegt bei den Bildern
  (`LICENSE-tabler-icons.txt`) und muss mitgeliefert werden.

## 20. Suche

### Umfang

- Durchsucht werden **Betreff, Absender, Empfänger (An, Kopie) und Text**.
- **Alle Ordner des aktuellen Kontos**, also auch Archiv-Jahresordner
  und Gesendet. Andere Konten werden nicht durchsucht.
- **Spam und Papierkorb sind ausgenommen.**

### Werkzeug: notmuch

- `grep` scheidet aus: Mailtexte liegen oft kodiert vor
  (quoted-printable, Base64), HTML enthält Tags, und jede Suche müsste
  alle Mails lesen.
- `notmuch` legt einen Suchindex an, dekodiert dabei die Mails und
  findet auch in vielen Jahren Archiv sofort. KielMail nutzt notmuch
  **nur zum Suchen**, nicht für dessen Schlagwort-Funktionen.
- Ein gemeinsamer Index über alle Konten. Die Einschränkung auf das
  aktuelle Konto und das Ausnehmen von Spam und Papierkorb geschieht in
  der Abfrage: Sie zählt die erlaubten Ordner auf (`folder:…`). Ein
  Ausschluss (`not folder:…`) würde auch Mails verstecken, von denen nur
  eine von mehreren Kopien im Papierkorb liegt.
- Nach jedem Abruf (`mbsync`) ruft KielMail `notmuch new` auf.
- Konfiguration wie bei den anderen Werkzeugen von KielMail erzeugt
  (`~/.config/kielmail/notmuch`, Aufruf mit gesetztem `NOTMUCH_CONFIG`).
  Eine vorhandene notmuch-Konfiguration des Nutzers bleibt unberührt, auch
  seine Hooks werden nicht ausgeführt (`notmuch new --no-hooks`).
- Auch vor jeder Suche wird der Index aufgefrischt, höchstens etwa
  3 Sekunden lang. Reicht das nicht, sucht KielMail mit dem Stand, der da
  ist, und lädt die Treffer neu, sobald der Rest im Hintergrund fertig ist.
- Der erste Durchlauf dauert bei großem Archiv einige Minuten; KielMail
  zeigt dabei einen Hinweis, damit niemand denkt, es hänge. Der Index
  braucht grob ein Zehntel des Platzes der Mails. Ist er vollständig, legt
  KielMail daneben die leere Datei `kielmail-complete` an. Fehlt sie (z. B.
  weil KielMail vorher beendet wurde), gilt der Index als nicht fertig.
- Meldet notmuch einen beschädigten Index, bietet KielMail beim Klick auf den
  Fehler in der Statuszeile an, ihn zu löschen und neu aufzubauen. Die Mails
  sind davon nicht betroffen.

### Bedienung

- Suchfeld in der Werkzeugleiste; `/` springt hinein, `Enter` sucht,
  `Escape` beendet die Suche.
- Die mittlere Spalte zeigt die Treffer als Unterhaltungen
  (Abschnitt 17). Oben eine Zeile „Suche: <begriff>“ mit Knopf zum
  Beenden. Bei jedem Treffer steht klein der Ordner, in dem er liegt
  (dritte Zeile, rechts).
- Ein Klick auf einen Ordner in der linken Spalte beendet die Suche.
- Gezeigt werden höchstens die **neuesten 1.000 Treffer** (Unterhaltungen).
  Gibt es mehr, steht unter „Suche: <begriff>“ die Gesamtzahl (von Dieter
  entschieden 28.12.2026).
- Nach der Suche ist keine Unterhaltung ausgewählt, denn das Auswählen
  würde sie als gelesen markieren.
- Einfache Eingabe: Wörter, gesucht wird in Betreff, Absender,
  Empfängern und Text.
- Gezielte Suche mit notmuch-Syntax möglich, z. B. `from:kassenwart`,
  `subject:Belege`, `date:2025`.
- Anführungszeichen und Klammern ohne Gegenstück (`5" Rohr`) zählen als
  gewöhnliche Zeichen.

### Aktionen in den Treffern

- Bei der Suche gibt es keinen aktuellen Ordner. Archivieren, Löschen,
  Verschieben, Gelesen und Stern wirken deshalb auf **alle Mails der
  Unterhaltung**, in welchem Ordner sie auch liegen, **außer auf die in
  Gesendet** (eigene Antworten bleiben dort, wie in Abschnitt 17).
- Liegt eine Unterhaltung **nur** in Gesendet, wirkt die Aktion dort.
- Liegt **dieselbe Mail mehrfach** im Konto (z. B. eine Mail an sich selbst in
  Posteingang und Gesendet), wirken Aktionen nur auf die **angezeigte Kopie**,
  nie auf die anderen (von Dieter entschieden 28.12.2026). Angezeigt wird zuerst
  die im Posteingang, dann die in einem anderen Ordner, dann die im Archiv,
  zuletzt die in Gesendet, Entwürfen oder Vorlagen.
- Auch **Entwürfe und Vorlagen** bleiben unberührt, damit eine
  angefangene Antwort nicht mitarchiviert oder mitgelöscht wird.
- Mails, die schon im Archiv oder im Zielordner liegen, bleiben, wo sie sind.
- Bleibt die Unterhaltung danach in den Treffern (z. B. nach dem
  Archivieren), wird die nächste Unterhaltung ausgewählt.

## 21. Ordnerstruktur im Repo

Ordner- und Dateinamen sind **englisch**, passend zu Code und
Kommentaren.

```
kielmail/
├── kielmail.tcl     Hauptprogramm, bindet alles per source ein
├── lib/             Module (theme.tcl und alle weiteren .tcl-Dateien)
├── msgs/            Übersetzungen (de.msg, …)
├── images/          PNGs + LICENSE-tabler-icons.txt
├── fonts/           Courier Prime + Lizenztext (OFL)
├── data/            Anbieterliste (Abschnitt 13), unindent.awk (Abschnitt 5)
├── tools/           Erzeugungsskripte, Quellen (SVGs) und Paketbau, nur für Entwickler
├── tests/           Testprogramme und Tests
├── .github/         Vorlage für Fehlermeldungen auf GitHub (Abschnitt 22)
├── DESIGN.md
├── CLAUDE.md
├── kielmail.desktop Vorlage für das Anwendungsmenü (Abschnitt 22)
├── LICENSE
└── README.md
```

- Was nur zum **Erzeugen** gebraucht wird (Python, `rsvg-convert`),
  liegt in `tools/`. Zum **Ausführen** von KielMail ist es nicht nötig.
- Bilder: `<name>-light.png` / `<name>-dark.png`. `theme.tcl` und die
  Erzeugungsskripte werden entsprechend angepasst.

### Umzug des bisherigen Stands (erster Arbeitsschritt für Claude Code)

| Bisher                                   | Neu                              |
|------------------------------------------|----------------------------------|
| `prototyp/theme.tcl`                     | `lib/theme.tcl`                  |
| `prototyp/themetest.tcl`, `schrifttest.tcl` | `tests/`                      |
| `prototyp/bilder/*-hell.png`, `*-dunkel.png` | `images/*-light.png`, `*-dark.png` |
| `prototyp/bilder/LICENSE-tabler-icons.txt` | `images/`                      |
| `kielmail-logo-*-28.png`, `-64.png`      | `images/kielmail-logo-28-light.png` usw. |
| `kielmail-logo-*.svg`, `logo-erzeugen.py`, `prototyp/bilder-erzeugen.py` | `tools/` |
| `logo.png` (alt, Schachbrettmuster)      | löschen                          |
| `prototyp/`                              | danach leer, löschen             |

Danach müssen `tests/themetest.tcl` und `tests/schrifttest.tcl`
weiterhin laufen.

## 22. Installation und Abhängigkeiten

KielMail läuft direkt aus dem Repo und setzt die externen Werkzeuge
voraus (KISS). Zusätzlich gibt es ein Debian-Paket (siehe unten).

### Debian-Paket

- `sh tools/build-deb.sh [tag [revision]]` baut
  `dist/kielmail_<version>-<revision>_all.deb` aus einem **Release-Tag**
  (ohne Angabe: der neueste), per `git archive`, also nie aus der
  Arbeitskopie. `dist/` steht in `.gitignore`.
  Weicht `set version` in `kielmail.tcl` vom Tag ab, bricht das Skript ab.
- **Paketrevision** (Standard `1`): zählt nur Änderungen am Paket, nicht
  am Programm, z. B. `0.17.3-1`. Mit jeder neuen KielMail-Version beginnt
  sie wieder bei `1`. Ohne sie hielte `apt` ein geändertes Paket derselben
  Version für schon installiert.
- Ins Paket kommt nur, was zum Betrieb nötig ist:

  | Ziel                                         | Inhalt |
  |----------------------------------------------|--------|
  | `/usr/share/kielmail/`                       | `kielmail.tcl`, `lib/`, `msgs/`, `images/`, `data/` |
  | `/usr/bin/kielmail`                          | Startskript `exec tclsh8.6 /usr/share/kielmail/kielmail.tcl "$@"` (ein Symlink geht nicht, `kielmail.tcl` findet seine Dateien über den eigenen Pfad) |
  | `/usr/share/fonts/truetype/kielmail/`        | Courier Prime aus `fonts/` |
  | `/usr/share/applications/kielmail.desktop`   | aus der Vorlage, `Exec=kielmail %u`, `Icon=kielmail` |
  | `/usr/share/icons/hicolor/{48x48,256x256}/apps/kielmail.png` | Menü-Icon |
  | `/usr/share/doc/kielmail/`                   | `copyright` (GPL-2, OFL-1.1, Tabler/MIT), `changelog.Debian.gz` |

  `tools/`, `tests/`, DESIGN.md, CLAUDE.md, README und Screenshots
  kommen nicht hinein.
- **Schrift:** Das Debian-Paket `fonts-courier-prime` taugt nicht: Alle
  Dateien melden dasselbe Gewicht, fontconfig liefert dann für normalen
  Text die fette Datei (geprüft 08.12.2026, Version 0+git20190115-4).
  Deshalb liefert das Paket die eigenen TTFs systemweit aus. KielMail findet
  sie über `fc-list` und kopiert nichts ins Home. Neben dem Debian-Paket
  gewinnt die eigene Kopie, weil ihre Gewichte stimmen.
- **Depends:** `tcl8.6`, `tk8.6`, `fontconfig` und **alle** Werkzeuge aus
  „Abhängigkeiten“, auch die optionalen (`isync`, `msmtp`, `mblaze`,
  `libsecret-tools`, `notmuch`, `khard`, `vdirsyncer`, `w3m`, `gnupg`,
  `xdg-utils`, `curl`, `tk-tktray`). Kein `Recommends`: Manche Systeme
  (z. B. MX Linux) installieren Empfehlungen nicht mit, und unerfahrene
  Nutzer hielten KielMail dann für halb kaputt (von Dieter entschieden
  08.12.2026). Die Prüfung beim Start bleibt für den Betrieb aus dem Repo.
- **isync ab 1.5:** `Depends` verlangt `isync (>= 1.5)`, denn KielMail
  schreibt in seine mbsyncrc `TLSType`. mbsync 1.4 (z. B. Debian 12) kennt
  nur `SSLType` und bricht ab, es könnte also keine Mail abgerufen werden.
  Ältere Versionen werden nicht unterstützt (von Dieter entschieden
  13.12.2026). Die README nennt die Mindestversion in der Tabelle
  „Abhängigkeiten“.
- Keine Maintainer-Skripte: Schrift-, Menü- und Icon-Cache aktualisiert
  Debian über Trigger selbst. `lintian` meldet nur die fehlende Manpage
  und `initial-upload-closes-no-bugs` (betrifft nur das Debian-Archiv).

### Anwendungsmenü

- `kielmail.desktop` ist eine Vorlage mit den Platzhaltern `@ROOT@` und
  `@EXEC@`, denn eine `.desktop`-Datei braucht feste Pfade und das Repo kann
  überall liegen. `@EXEC@` bekommt nur Anführungszeichen, wenn der Pfad sie
  braucht, denn `xdg-mime` versteht sie nicht.
- `sh tools/install-desktop.sh` setzt den echten Pfad ein und schreibt nach
  `~/.local/share/applications/`. Ein vorhandener Eintrag wird als `.bak`
  gesichert. `Terminal=false`: KielMail startet ohne Terminal.
- **Icon:** Das Logo ist für ein Menü zu breit. Deshalb gibt es ein eigenes
  quadratisches Icon: das Schiff schräg von vorn auf einer dunkelblauen Kachel,
  die auf hellen und dunklen Leisten gleich wirkt. Quelle `tools/kielmail-icon.svg`,
  erzeugt mit `rsvg-convert` als `images/kielmail-icon-256.png` und `-48.png`.
  Es gilt auch für Titel- und Taskleiste; in der Werkzeugleiste und bei
  „Über KielMail“ bleibt das breite Logo.

### Standard-Mailprogramm

- `kielmail.desktop` meldet KielMail mit
  `MimeType=x-scheme-handler/mailto;` und `%u` als Programm für `mailto:`
  an. Das macht es nur zur Auswahl, nicht zum Standard.
- **Festgelegt wird nur auf ausdrücklichen Wunsch:** Der Knopf „Als
  Standard-Mailprogramm festlegen“ unter Bearbeiten → Einstellungen ruft
  `xdg-mime default` auf und wirkt sofort. Der Menüeintrag wird wie bei
  `xdg-mime` im Benutzerordner und in den Systemordnern gesucht (auch
  `/usr/local/share/applications`). Fehlt er, nennt KielMail den Befehl
  `sh tools/install-desktop.sh`, ist er veraltet, die Datei und die nötigen
  Änderungen. Liegt KielMail in
  einem Ordner mit Leerzeichen, kann `xdg-mime` die Festlegung nicht
  bestätigen, dann erscheint eine Meldung.
- **XFCE** entscheidet nicht über `xdg-mime`, sondern über sein bevorzugtes
  E-Mail-Programm. Unter XFCE schreibt der Knopf deshalb zusätzlich
  `~/.local/share/xfce4/helpers/kielmail.desktop` und ändert in
  `~/.config/xfce4/helpers.rc` nur die Zeile `MailReader`. Als Standard gilt
  KielMail dort erst, wenn beides stimmt.
- Beim Start nimmt KielMail einen `mailto:`-Link als Argument entgegen.
  **Läuft es schon**, schreibt der neue Prozess den Link in eine Named Pipe
  und endet, bevor Tk geladen wird. Das laufende Programm öffnet das
  Schreibfenster.
- **Nur eine Instanz:** Wird KielMail ohne Link gestartet, während es schon
  läuft, schreibt der neue Prozess die Zeile `show` in dieselbe Pipe und
  endet ebenfalls vor Tk. Das laufende Programm holt sein Hauptfenster nach
  vorn, auch aus dem minimierten Zustand. Ein Hinweis erscheint nicht.
- Die Pipe liegt in `$XDG_RUNTIME_DIR/kielmail-pipe/` (ersatzweise unter
  `~/.cache`), der Ordner hat die Rechte `0700`. Sie wird nicht blockierend
  geöffnet, eine nach einem Absturz übrige Pipe hält den Start also nicht auf.
- Links sind Daten: nur eine Zeile, höchstens 4000 Bytes (passt in ein
  unteilbares Schreiben in die Pipe), nur `mailto:`.
- **Was aus einem Link von außen übernommen wird** (RFC 6068, von Dieter
  entschieden 16.12.2026): `to` (vor dem `?` und als Parameter), `cc`, `bcc`,
  `subject`, `body` und, nur nach Rückfrage, `attach=` (so übergeben `xdg-email` und Thunars
  „Senden an → E-Mail-Empfänger“ Dateien). Prozent-Kodierung wird aufgelöst,
  mehrere Empfänger und mehrfache Parameter werden zusammengefasst, `+` bleibt
  ein Pluszeichen. Betreff nur einzeilig und höchstens 200 Zeichen, im Text
  wird `%0D%0A` zum Zeilenumbruch. Andere Parameter werden übergangen. Steht
  eine Blindkopie im Link, ist das Feld sichtbar. Gesendet wird nie von selbst.
- Links **in Mails** übernehmen weiterhin nur An und Betreff (Abschnitt 4,
  „Links“).
- **`--attach <Datei …>`:** Alle folgenden Argumente bis zur nächsten Option
  oder zum Link sind Dateien. Der neue Prozess macht daraus volle Pfade und
  hängt sie als `attach=` an den Link an. Es gibt also nur einen Weg, und
  dieselben Regeln gelten. Ohne Link entsteht `mailto:?attach=…`.
- **Schutzregeln für Anhänge aus Links:** KielMail kann einen Aufruf aus dem
  Browser nicht von einem aus Thunar unterscheiden, und eine Webseite könnte
  `attach=~/.ssh/id_rsa` anbieten (bekannte Angriffsart, 2020 u. a. bei
  Thunderbird und Evolution). Deshalb wird nur angehängt, was nach dem
  Auflösen aller symbolischen Links (`realpath -e`):
  - ein voller Pfad ist (auch `file:///…`, `file://localhost/…`),
  - keinen Pfadteil hat, der mit `.` beginnt (versteckte Dateien und Ordner
    wie `~/.ssh`, `~/.gnupg`),
  - nicht unter `/proc`, `/sys` oder `/dev` liegt,
  - eine normale, lesbare Datei ist.

  Angehängt wird der echte Pfad. Abgelehnte Dateien nennt die Statuszeile
  („Diese Dateien wurden nicht angehängt: …“), für sie gibt es keinen Dialog.
  Die Grenze für große Anhänge fragt erst beim Senden (Abschnitt 8).
- **Rückfrage vor jedem Anhängen aus einem Link** (von Dieter entschieden
  17.12.2026): Die Schutzregeln allein reichen nicht, denn eine Webseite kann
  auch eine gewöhnliche Datei wie `~/Dokumente/Steuer.pdf` nennen, und im
  Schreibfenster übersieht man sie leicht. Das ist eine bekannte Lücke
  (CVE-2026-13324 bei Geary; „Mailto: Me Your Secrets“, 2020).
  - Ein eigener Dialog erscheint, **bevor** das Schreibfenster aufgeht. Er
    nennt die Anzahl und jede Datei mit ihrem **vollen, echten Pfad**. Lange
    Pfade werden umbrochen, nie gekürzt; viele Dateien lassen sich scrollen.
    Steuer- und Richtungszeichen im Pfad erscheinen als `?`.
  - Voreinstellung ist **„Nicht anhängen“** (auch bei `Esc` und beim
    Schließen). Die Mail öffnet sich dann ohne Anhang, die übrigen Teile des
    Links bleiben, und die Statuszeile sagt es.
  - Die Frage kommt auch bei `--attach` und Thunars „Senden an“, weil sich die
    Wege nicht unterscheiden lassen. Es gibt keine Einstellung zum Abschalten.
  - Jeder Link hat seine eigene Frage; eine Antwort gilt nie für einen zweiten.

### Start im Tray

- `kielmail.tcl -m` bzw. `--minimized` startet KielMail **ohne sichtbares
  Fenster**; im Tray (Infobereich der Leiste) erscheint ein Symbol.
  Ohne `-m` gibt es **kein** Tray-Symbol und alles bleibt wie bisher.
- **Symbol:** ein heller Briefumschlag mit dunkler Umrandung, **immer hell**,
  unabhängig vom Hell/Dunkel-Schalter: KielMail kennt die Farbe der Leiste
  nicht, und ein dunkler Umschlag wirkt merkwürdig. Die Umrandung macht ihn
  auf jeder Leiste sichtbar. Er ist rechteckig (22 × 16 Pixel in einem Bild
  von 22 × 22) und **pixelgenau ohne Kantenglättung** gezeichnet: Der Tray
  von XFCE kann über tktray keine halbdurchsichtigen Pixel darstellen und
  macht daraus weiße und schwarze Säume (am 02.12.2026 auf Dieters Rechner
  gesehen). Jedes Pixel ist deshalb ganz sichtbar oder ganz durchsichtig.
- Hat irgendein **Posteingang** (eines beliebigen Kontos) ungelesene Mails,
  trägt der Umschlag unten rechts einen **Punkt in Akzentblau** (`accent`
  der dunklen Palette, `#6FA7DC`, Abschnitt 19) mit dunklem Rand.
  Der Punkt verschwindet, sobald alles gelesen ist. Aktualisiert wird er
  zusammen mit den Zählern der linken Spalte (Abschnitt 18).
- **Linksklick** auf das Symbol holt das Hauptfenster nach vorn (wie der
  zweite Start, siehe „Nur eine Instanz“).
- **Fenster schließen** versteckt das Hauptfenster nur, KielMail läuft im
  Tray weiter (Abruf im Intervall eingeschlossen). Ganz beendet wird mit
  `Strg+Q`, Datei → Beenden oder dem Rechtsklickmenü.
- **Rechtsklick** öffnet ein Menü: „KielMail anzeigen“, „KielMail beenden“.
  Beenden fragt wie immer bei offenen Schreibfenstern nach.
- **Technik:** Tk 8.6 kann kein Tray-Symbol anzeigen. Dafür dient die
  Tk-Erweiterung **tktray** (`package require tktray`, Protokoll von
  freedesktop.org/XEmbed). Sie ist optional (siehe „Abhängigkeiten“).
- **Sicherheitsnetze**, damit KielMail nie unsichtbar und unerreichbar läuft:
  - Fehlt tktray, startet `-m` ganz normal mit sichtbarem Fenster.
  - Ist das Symbol nach 3 Sekunden nicht in einem Tray angedockt (z. B.
    GNOME unter Wayland ohne Erweiterung), wird das Fenster gezeigt und
    Schließen beendet KielMail wieder wie ohne `-m`.
  - **Cinnamon:** Dessen Tray schickt Klicks künstlich (`XSendEvent`) an
    das äußere Fenster des Symbols; tktray 1.3.9 wertet Klicks nur im
    inneren Fenster aus. Das Symbol erschiene, ließe sich aber weder mit
    links noch mit rechts anklicken (am 14.12.2026 unter LMDE 7 gesehen,
    im Xvfb nachgestellt). Enthält `XDG_CURRENT_DESKTOP` `Cinnamon` oder
    `X-Cinnamon` und ist tktray höchstens 1.3.9, gilt deshalb dasselbe wie
    ohne tktray: `-m` zeigt das Fenster, kein Symbol. Ein repariertes
    tktray (neuer als 1.3.9) hebt das von selbst auf. Der Patch dafür
    liegt in `tools/tktray-cinnamon-klicks.patch` (Format für
    `debian/patches`): Der generische Handler von tktray reicht Klicks
    auf das äußere Fenster an das Symbol weiter und erhöht die Version
    auf 1.3.10.
  - Ein mit `-m` nie gezeigtes Fenster hat keine echte Größe: Beim
    Beenden werden Fenstergröße und Spaltenbreiten dann nicht gespeichert.
  - Ein zweiter Start holt das Fenster ohnehin immer nach vorn.

### Beim Anmelden im Tray starten

- Unter Bearbeiten → Einstellungen, Reiter „Allgemein“, gibt es den Haken
  „KielMail beim Anmelden im Tray starten“. Er wirkt beim Speichern.
- **Technik:** Autostart nach freedesktop.org: KielMail legt
  `~/.config/autostart/kielmail.desktop` an (bzw. unter
  `$XDG_CONFIG_HOME`) und löscht die Datei beim Abschalten wieder.
  Das verstehen XFCE, KDE, MATE, LXQt, Cinnamon und GNOME.
- **Die Datei ist die Einstellung**, in `kielmail.conf` steht nichts
  dazu. Der Haken ist gesetzt, wenn die Datei da ist und nicht
  `Hidden=true` oder `X-GNOME-Autostart-enabled=false` enthält. So
  schreiben XFCE („Sitzung und Startverhalten“) und GNOME das Abschalten in
  die Datei; KielMail zeigt dann keinen Haken. Wird der Haken wieder gesetzt, schreibt KielMail die Datei neu.
- **Befehl:** `Exec=<programm> --autostart`. Beim Debian-Paket ist das
  Programm `kielmail` (KielMail liegt in `/usr/share/kielmail`), sonst der
  Pfad zu `kielmail.tcl`, in Anführungszeichen, wenn er sie braucht.
- **Verschobenes Repo:** Ist der Autostart eingeschaltet und stimmt der
  Befehl in der Datei nicht mehr, schreibt KielMail sie beim Start still neu.
- `--autostart` wirkt wie `-m`, wartet aber **20 Sekunden** statt 3 auf
  einen Tray: Beim Anmelden startet die Leiste oft erst nach KielMail.
  tktray dockt von selbst an, sobald ein Tray erscheint.
- **Fehlt tktray** oder läuft **Cinnamon** (siehe „Start im Tray“), ist
  der Haken ausgegraut, darunter steht der Grund. Eine schon vorhandene
  Datei bleibt dann unberührt.

### Courier Prime

- Tk liest die verfügbaren Schriften einmal beim Laden ein. Deshalb
  startet `kielmail.tcl` mit **`tclsh`**, nicht mit `wish`, und lädt
  Tk erst mit `package require Tk`, **nachdem** die Schrift geprüft ist.
- Fehlt Courier Prime (Prüfung über `fc-list`), kopiert KielMail die
  Dateien aus `fonts/` nach `~/.local/share/fonts/kielmail/` und ruft
  `fc-cache` für diesen Ordner auf. Danach wird Tk geladen.
- **Geprüft (20.11.2026, Debian 13, Tk 8.6.16):** Tk findet die Schrift
  im selben Start, auch wenn `~/.local/share/fonts` vorher nicht
  existierte. Der Hinweis „Schrift installiert, wirksam nach Neustart“
  mit Rückfallebene (Abschnitt 6) bleibt als Sicherheitsnetz im Code.

### Abhängigkeiten

Beim Start prüft KielMail mit `auto_execok`, welche Werkzeuge
vorhanden sind, die Tk-Erweiterung tktray mit `package require`.

| Werkzeug                         | Fehlt es …                                         |
|----------------------------------|----------------------------------------------------|
| `mbsync` (isync), `msmtp`, mblaze, `secret-tool` | **Pflicht:** Dialog mit den fehlenden Werkzeugen und Paketnamen, dann Programmende |
| `notmuch`                        | Suche nicht verfügbar                              |
| `khard`, `vdirsyncer`            | keine CardDAV-Kontakte; Vervollständigung nur aus gesammelten Adressen |
| `w3m`                            | reine HTML-Mails nur über „Im Browser öffnen“      |
| `gpg`                            | keine Signatur- und Verschlüsselungsfunktionen     |
| `xdg-open`                       | „Im Browser öffnen“ und Öffnen von Anhängen nicht verfügbar |
| `curl`                           | keine Anzeige der Speicherbelegung, keine Suche nach Updates |
| `tktray` (Tk-Erweiterung)        | `-m` startet mit sichtbarem Fenster, kein Tray-Symbol, kein Start im Tray beim Anmelden |

- Fehlt ein **optionales** Werkzeug, erscheint **einmalig** ein Hinweis,
  welche Funktionen deshalb fehlen (nicht bei jedem Start). Gemerkt
  wird das in der Einstellungsdatei; fehlt später ein weiteres Programm,
  kommt der Hinweis für dieses erneut.
- **Hilfe → Systemprüfung** zeigt jederzeit alle Werkzeuge mit Status:
  vorhanden / fehlt / was dann nicht geht.
  Sie prüft jedes Mal neu. Wurde notmuch inzwischen installiert, ist das
  Suchfeld danach frei, ohne Neustart.
- Menüpunkte und Knöpfe für fehlende Funktionen werden ausgeblendet
  oder deaktiviert, nicht erst beim Anklicken mit Fehler quittiert.
- Die Paketnamen für **Debian und Arch/Artix** stehen in der
  `README.md`. Sie unterscheiden sich teilweise (z. B. `secret-tool` in
  Debian-Paket `libsecret-tools`) und werden beim Schreiben **geprüft**,
  nicht aus dem Gedächtnis übernommen.

### Nach Updates suchen

- **Hilfe → Nach Updates suchen** fragt GitHub, ob es eine neuere Version
  gibt. **Nur auf Klick**, nie automatisch: KielMail lädt von sich aus
  nichts aus dem Netz.
- **Technik:** `curl` fragt `https://github.com/hadisch/kielmail/releases/latest`
  ab, ohne der Umleitung zu folgen. GitHub leitet auf
  `…/releases/tag/vX.Y.Z` des neuesten Releases um; die Version steht also
  in der Adresse. Kein HTML, kein JSON. Entwürfe und Vorabversionen zählt
  GitHub dabei nicht mit.
- Die Abfrage läuft **im Hintergrund** mit Zeitlimit (15 Sekunden), die
  Oberfläche bleibt bedienbar. Die Statuszeile zeigt „Suche nach Updates …“.
- Verglichen wird mit `package vcompare` (0.10.0 ist neuer als 0.9.0).
- **Keine neue Version:** Meldung „Keine neue Version vorhanden.“ mit der
  installierten Version.
- **Neue Version:** Rückfrage „Version X ist verfügbar (installiert: Y).
  Seite des Releases im Browser öffnen?“ mit [Ja] und [Nein], wie alle
  Rückfragen in KielMail (`tk_messageBox` kennt keine eigenen
  Beschriftungen). „Ja“ gibt die Seite des Releases an `xdg-open`.
- **Fehler** (kein Netz, Zeitlimit, unerwartete Antwort): verständliche
  Meldung, z. B. „GitHub ist nicht erreichbar.“, darunter die Meldung von
  `curl`. Aus der Antwort wird nur die Versionsnummer übernommen (feste
  Form `…/releases/tag/v1.2.3`); die geöffnete Adresse baut KielMail selbst.
- Ohne `curl` oder `xdg-open` ist der Menüeintrag ausgegraut.
- Das GitHub-Release legt Dieter von Hand an. Es kann kurz hinter dem Tag
  auf Forgejo liegen; das ist gewollt.

### Fehler melden

- **Hilfe → Fehler melden …** zeigt einen Dialog mit Systeminfos: Versionen
  von KielMail und Tcl/Tk, Distribution (`PRETTY_NAME` aus
  `/etc/os-release`), Versionen von `mbsync`, `msmtp` und `gpg`.
- **Keine Mailadressen, Kontonamen oder Mailinhalte.** Von den Werkzeugen
  wird nur die Versionsnummer aus der ersten Zeile von `--version`
  übernommen: `msmtp` und `gpg` geben darunter auch Pfade aus, in denen
  der Benutzername steht.
- **Es wird nie etwas automatisch gesendet.** Knöpfe:
  - **„Kopieren“**: Systeminfos in die Zwischenablage.
  - **„Auf GitHub melden“**: öffnet
    `https://github.com/hadisch/kielmail/issues/new` mit der Vorlage
    `.github/ISSUE_TEMPLATE/bug_report.yml` über `xdg-open`. Die
    Systeminfos stehen schon im Feld `system`. Diese `id` in der Vorlage
    und der Name in der Adresse müssen übereinstimmen. Ohne `xdg-open`
    ist der Knopf ausgegraut.
  - **„Per Mail melden“**: öffnet das Schreibfenster mit einer neuen Mail
    an `info@kielmail.org`, Betreff mit Versionsnummer, die Systeminfos
    im Text. Absender ist das angezeigte Konto, sonst das erste.

## 23. Vorlagen

Für wiederkehrende Mails (z. B. Munitionsbestellung, Zuweisung eines
Mailkontos an neue Vorstandsmitglieder).

### Ordner

- **Vorlagen** ist ein Standardordner. Er wird im Reiter „Ordner“ des
  Kontos zugeordnet (Abschnitt 13), da er je nach Anbieter „Templates“
  oder „Vorlagen“ heißt. KielMail schlägt die Zuordnung anhand des
  Namens vor.
- Linke Spalte: nach den Entwürfen, Symbol Tabler `files` in der
  Farbe der Entwürfe, kein Zähler (Abschnitt 18).
- Ist kein Vorlagen-Ordner zugeordnet, sind die Funktionen dieses
  Abschnitts für das Konto ausgeblendet.

### Neue Mail aus einer Vorlage

- Im Vorlagen-Ordner: **`Enter`** oder **Doppelklick** auf eine
  Vorlage, außerdem Menü Nachricht → „Als neue Nachricht verwenden“
  und dasselbe im Rechtsklickmenü der Liste.
- Öffnet das Schreibfenster (Abschnitt 8) mit einer **Kopie** der
  Vorlage: An, Kopie, Blindkopie, Betreff, Text und Anhänge.
- Absender ist das Konto des Vorlagen-Ordners (unter „Von“ änderbar).
- **Die Vorlage selbst bleibt unverändert.** Message-ID und Datum
  werden wie bei jeder neuen Mail erst beim Senden erzeugt.
- **Signatur:** Enthält die Vorlage bereits einen Signaturtrenner
  `-- `, fügt KielMail keine weitere Signatur ein. Sonst wird die
  Signatur des Kontos wie gewohnt angehängt.
- Menü Nachricht: „Als neue Nachricht verwenden“ ist außerhalb des
  Vorlagen-Ordners ausgegraut. Auf einer Karte steht derselbe Punkt
  unter „Mehr“.
- Jedes Öffnen ergibt ein neues Fenster. Bleibt die Kopie unverändert,
  schließt es ohne Rückfrage.

### Vorlage anlegen

- Im Schreibfenster: Knopf **„Als Vorlage speichern“** neben „Entwurf
  speichern“. Gespeichert wird der aktuelle Inhalt (Empfänger, Betreff,
  Text, Anhänge) im Vorlagen-Ordner des unter „Von“ gewählten Kontos.
  mbsync überträgt ihn beim nächsten Abruf auf den Server.
- Das Schreibfenster bleibt danach offen; man kann die Mail also als
  Vorlage sichern und anschließend trotzdem senden. Ein Entwurf des
  Fensters bleibt davon unberührt.
- Die **Signatur des gewählten Kontos** wird beim Speichern entfernt,
  damit jede neue Mail die aktuelle Signatur bekommt. Eine von Hand
  geschriebene, abweichende Signatur bleibt in der Vorlage.
- Eine Vorlage speichert kein `In-Reply-To` und keine `References`.
- Der Knopf ist nur sichtbar, wenn das unter „Von“ gewählte Konto einen
  Vorlagen-Ordner hat.
- Technisch wie das Speichern eines Entwurfs (lokales Maildir), nur in
  einem anderen Ordner.

### Vorlage ändern

- Bewusst einfach: Vorlage als neue Nachricht öffnen, ändern, „Als
  Vorlage speichern“, die alte Vorlage löschen. Kein eigener
  Bearbeitungsmodus.

## 24. Offene Punkte

- [x] Inhalt der Menüs (Abschnitt 11)
- [x] Ablage der Passwörter (Abschnitt 12: Schlüsselbund)
- [x] Dialog „Konten bearbeiten“ (Abschnitt 13)
- [x] Kontakte und Adressvervollständigung (Abschnitt 14)
- [x] Tastaturbedienung wie bei Mutt (Abschnitt 15)
- [x] Archivieren in Jahresordner (Abschnitt 16)
- [x] Fenster zum Schreiben (Abschnitt 8)
- [x] Format ausgehender Mails (Abschnitt 8)
- [x] Linke Spalte (Abschnitt 18)
- [x] Mittlere Spalte (Abschnitt 17)
- [x] Schalter Hell/Dunkel (Abschnitt 9)
- [x] Theme und Farbpalette (Abschnitt 19)
- [x] Suche (Abschnitt 20)
- [x] Ordnerstruktur im Repo (Abschnitt 21)
- [x] Installation und Abhängigkeiten (Abschnitt 22)

- [x] Quelle von Courier Prime (Abschnitt 6: Google Fonts)
- [x] Format der Einstellungsdatei (Abschnitt 12: INI)

- [x] Linke Spalte, Kontozeile: Adresse als Tooltip (Abschnitt 18)
- [x] Anzeige des Abrufs und seiner Fehler (Abschnitte 3 und 12: Statuszeile)
- [x] Automatischer Abruf beim Start und im Intervall (Abschnitt 12)
- [x] Fenstergröße und Spaltenbreiten merken (Abschnitte 3 und 12)
- [x] Eigene Ordner unter `INBOX` ohne Präfix anzeigen (Abschnitt 18)
- [x] Zähler der Entwürfe: normale Schrift statt grau (Abschnitt 18)
- [x] Rechtsklickmenü der Ordner: Verhalten und Umsetzung (Abschnitt 18)
- [x] Mittlere Spalte: Menge, HTML-Vorschau, Startordner, eigenes mblaze-Verzeichnis (Abschnitt 17)
- [x] Farben der Symbole in der Liste (Abschnitt 17)
- [x] Kartenansicht: Anzeige bei Auswahl, gelesen beim Anzeigen (Abschnitt 4)
- [x] Kartenansicht: Zitate ab 4 Zeilen einklappen, Knöpfe rechts in der Kopfzeile (Abschnitt 4)
- [x] Aktionen auf Mails: Löschen im Papierkorb, Auswahl danach, Server, N/F (Abschnitt 17)
- [x] Papierkorb leeren, Spam leeren (Abschnitt 18)
- [x] Dialog „Verschieben nach …“: Suchfeld und Liste, nur eigenes Konto (Abschnitt 17)
- [x] Kontextmenü (Rechtsklick) in der Liste der Unterhaltungen (Abschnitt 17)
- [x] Im Browser öffnen: fremde Inhalte gesperrt oder „mit Bildern“, Hinweis bei reinen HTML-Mails (Abschnitt 5)
- [x] Anhänge: ausführbare Typen nur speichern, „Anhänge speichern“ für die ganze Unterhaltung (Abschnitt 4)
- [x] Menü „Ansicht“: Schrift nur Mailtext, nur „Zitate immer“ wird gemerkt (Abschnitt 4)
- [x] Weiterleiten: im Text, mit Anhängen; Betreffkürzel; Zielmail beim Antworten (Abschnitt 8)
- [x] Namen in An/Kopie/Blindkopie kodiert KielMail selbst (Abschnitt 8)
- [x] Entwürfe: Schließen, Öffnen, Abgleich mit dem Server, Anhänge (Abschnitt 8)
- [x] Eigener Editor als Normalfall, externer nur wenn eingestellt (Abschnitt 8)
- [x] Suche: Aktionen auf Unterhaltungen aus mehreren Ordnern (Abschnitt 20)
- [x] Suche: Einfache Wörter finden auch Empfänger (Abschnitt 20)
- [x] Suche: Aktionen auf Unterhaltungen lassen Entwürfe und Vorlagen unberührt (Abschnitt 20)
- [x] Im Browser öffnen, mit Bildern: Skripte trotzdem gesperrt (Abschnitt 5)
- [x] Adressvervollständigung auch im Feld Blindkopie (Abschnitte 8 und 14)
- [x] In Nachricht suchen: Treffer klappen Mails und Zitate auf (Abschnitt 4)
- [x] Taste `c`: nur Ordner des aktuellen Kontos, wie beim Verschieben (Abschnitt 15)
- [x] GnuPG: Abzeichen, Entschlüsseln per Klick, nur PGP/MIME (Abschnitt 4)
- [x] GnuPG: Rückfrage bei unbestätigten Schlüsseln, keine verschlüsselten Entwürfe (Abschnitt 8)
- [x] GnuPG: Externer Editor ist bei „Verschlüsseln“ gesperrt (Abschnitt 8)
- [x] Start über das Anwendungsmenü ohne Terminal (Abschnitt 22)
- [x] Speicherbelegung: Punkt vor dem Kontonamen, Limit nur vom Server (Abschnitt 18)
- [x] Größe von Anhängen: Grenze für alle Konten, Rückfrage beim Anhängen oder Senden (Abschnitt 8)
- [x] Archivieren: Rückfrage nur bei der Taste `a` (Abschnitt 16)
- [x] Standard-Mailprogramm: Anmeldung, Named Pipe, Knopf in den Einstellungen (Abschnitt 22)
- [x] Dialog „Einstellungen“ in drei Reitern, passt auch auf kleine Bildschirme (Abschnitt 8)
- [x] Eigene Kopfzeilen je Konto: eigener Reiter, beliebige Namen außer Sperrliste, auch in Entwürfen und Vorlagen (Abschnitt 13)
- [x] Anbieterliste: nur Anbieter ohne Extrabehandlung, keine Hinweise auf App-Passwörter (Abschnitt 13)
- [x] Neues Farbschema in Blaugrau nach dem Vorbild von Sublime Merge, flache Knöpfe und Reiter (Abschnitt 19)
- [x] Start im Tray mit `-m`: tktray, Symbol nur mit `-m`, Punkt bei Ungelesenen im Posteingang, Umschlag immer hell (Abschnitt 22)
- [x] Beim Anmelden im Tray starten: Autostart-Datei ist die Einstellung, `--autostart` wartet 20 Sekunden (Abschnitt 22)
- [x] Nach Updates suchen: nur auf Klick, Umleitung von `releases/latest`, Rückfrage vor dem Browser (Abschnitt 22)
- [x] Tray unter Cinnamon: kein Symbol und kein Autostart, solange tktray höchstens 1.3.9 ist; Patch für tktray (Abschnitt 22)
- [x] mailto von außen: An, Kopie, Blindkopie, Betreff, Text und `attach=` mit Schutzregeln, `--attach` (Abschnitt 22)
- [x] Anhänge aus Links: immer eine Rückfrage mit den vollen Pfaden (Abschnitt 22)
- [x] Fehlgeschlagenes Senden: Mail in die Entwürfe, Fenster bleibt offen, bei „Verschlüsseln“ kein Entwurf (Abschnitt 8)
- [x] Absender in der Karte: Adressen im Namen weglassen, die echte nie kürzen (Abschnitt 4)
- [x] Beenden während des Sendens: warten oder abbrechen, Abbrechen legt die Mail in die Entwürfe (Abschnitt 8)
- [x] Weitere Absenderadressen: ein Feld je Konto, Wahl beim Antworten und Weiterleiten, Auswahl im Absenderfeld (Abschnitte 8 und 13)
- [x] Während des Sendens: „Verschlüsseln“, „Signieren“ und „Von“ gesperrt (Abschnitt 8)
- [x] Hängender Versand: Abbruch nach 2 Minuten ohne Fortschritt (Abschnitt 8)
- [x] Alias als Absender auch im Umschlag (Abschnitte 8 und 13)
- [x] Fehler melden: nur Versionen, GitHub-Seite oder neue Mail, nie automatisch (Abschnitt 22)
- [x] Mehrfach vorhandene Mails: Aktionen nur auf die angezeigte Kopie (Abschnitt 20)
- [x] Konto auf anderen Server oder anderes Postfach umgestellt: nachfragen, nie löschen (Abschnitt 13)
- [x] Entwurf merkt sich „Signieren“ (Abschnitt 8)
- [x] Suche: höchstens die neuesten 1.000 Treffer, mit Gesamtzahl (Abschnitt 20)
- [x] Neues Konto findet lokale Mails eines entfernten Kontos vor: nachfragen (Abschnitt 13)
- [ ] GNOME Shell mit Tray-Erweiterung: Klicks auf das Symbol ungeprüft, womöglich dasselbe Problem wie bei Cinnamon (Abschnitt 22)
- [x] Adressen mit Umlaut-Domain: Eingabe als `xn--…`, vorerst keine Umrechnung (Abschnitt 13)

Alle übrigen Punkte des Entwurfs sind entschieden. Neue Fragen, die beim
Programmieren auftauchen, werden hier ergänzt.
