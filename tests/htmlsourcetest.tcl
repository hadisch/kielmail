#!/usr/bin/env tclsh
# KielMail - test of mails with HTML source, style sheets or scripts in the
# text part, or with an empty text part next to the HTML part
# (DESIGN.md, section 5; message::use_html_part). Runs without a window.
# Uses a temporary home folder, only addresses at example.org, sends nothing.
# Usage: tclsh tests/htmlsourcetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] htmlsourcetest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message browser threads gpg cardview attach outgoing reply send forward folderops drafts templates} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de

set failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what:\n  bekommen: \"$result\"\n  erwartet: \"$expected\""
        incr ::failed
    }
}

set id [accounts::create Test]
accounts::put $id address ich@example.org
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# filter for HTML, as in the program
if {![syscheck::have w3m]} {
    puts "w3m ist nicht installiert, Test übersprungen"
    file delete -force $home
    exit 0
}

# --- Building the mails ---

# One part of a mail. encoding: 8bit, base64 or quoted-printable;
# name: name of the file for an attachment, "" for a normal part.
proc part {type text {charset utf-8} {encoding 8bit} {name ""}} {
    set bytes [encoding convertto [string map {iso- iso} $charset] $text]
    switch $encoding {
        base64 {
            set bytes [binary encode base64 -maxlen 76 $bytes]
        }
        quoted-printable {
            # "=" and everything that is not ASCII as =XX
            set out ""
            foreach char [split $bytes ""] {
                scan $char %c code
                append out [expr {$code > 126 || $char eq "=" ? [format =%02X $code] : $char}]
            }
            set bytes $out
        }
    }
    set head "Content-Type: $type; charset=$charset\nContent-Transfer-Encoding: $encoding\n"
    if {$name ne ""} {
        append head "Content-Disposition: attachment; filename=\"$name\"\n"
    }
    return "$head\n$bytes\n"
}
# Several parts as one group; kind: alternative, mixed or related
proc group {kind args} {
    set boundary "B[incr ::boundaries]"
    set text "Content-Type: multipart/$kind; boundary=\"$boundary\"\n\n"
    foreach part $args {
        append text "--$boundary\n$part"
    }
    return "$text--$boundary--\n"
}
# Write a mail with this content into the inbox; returns its path
proc mail {content} {
    set dir [file join [accounts::maildir $::id] INBOX cur]
    file mkdir $dir
    set file [file join $dir [incr ::number].test:2,S]
    set fd [open $file wb]
    puts -nonewline $fd "From: Shop <shop@example.org>\nTo: ich@example.org\nSubject: Test\nDate: Fri, 18 Dec 2026 10:00:00 +0100\nMIME-Version: 1.0\n$content"
    close $fd
    return $file
}

# Check the text and the note in the card, the preview, reply and forward
proc check {what content text note} {
    set file [mail $content]
    puts "--- $what"
    set card [cardview::content $file]
    expect "Karte" [dict get $card body] $text
    expect "  Hinweis" [dict get $card html_only] $note
    # The preview has everything on one line, at most 200 characters
    expect "  Vorschau" [threads::preview $file] \
        [string range [string trim [regsub -all {\s+} $text " "]] 0 199]
    expect "  Antwort" [string match "*\n[reply::quote $text]\n" [dict get [reply::fields $file 0] body]] 1
    expect "  Weiterleiten" [string match "*\n\n$text\n" [dict get [forward::fields $file] body]] 1
    # A draft or template opened again shows the same
    expect "  Entwurf" [dict get [drafts::fields $file $::id INBOX] body] $text
    expect "  Vorlage" [dict get [templates::fields $file $::id] body] $text
    return $file
}

# HTML source in the text part, and the real HTML. No glob characters
# like * ? [ ] in the texts: "check" compares with string match.
set source "<!DOCTYPE html>\n<html><body><p>QUELLE für Grüße</p></body></html>"
set html "<!DOCTYPE html>\n<html><body><p>Schöne Grüße aus Köln</p></body></html>"
set good "Schöne Grüße aus Köln"

# --- Broken mails: shown like mails that have only HTML ---
foreach {charset encoding} {
    utf-8 quoted-printable   utf-8 base64   utf-8 8bit
    iso-8859-1 quoted-printable   iso-8859-1 base64
} {
    check "fehlerhaft, $charset, $encoding" [group alternative \
        [part text/plain $source $charset $encoding] \
        [part text/html $html $charset $encoding]] $good 1
}
foreach {what start} [list \
    "Doctype klein, Leerzeilen davor" "\n\n  \n<!doctype html>\n<html>" \
    "nur <html>"                      "<html>" \
    "<HTML> mit Attribut"             "<HTML lang=\"de\">" \
    "BOM davor"                       "\ufeff<!DOCTYPE html><html>" \
    "langer Doctype"                  "<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 4.01//EN\">\n<html>" \
] {
    check $what [group alternative [part text/plain "$start<p>QUELLE</p></html>" utf-8 base64] \
        [part text/html $html]] $good 1
}
check "HTML mit eingebettetem Bild (related)" [group alternative [part text/plain $source] \
    [group related [part text/html $html] [part image/png xx utf-8 base64 bild.png]]] $good 1

# With a text file: the card shows it as before, the quote does not
set file [mail [group mixed [group alternative [part text/plain $source] [part text/html $html]] \
    [part text/plain ANHANG utf-8 8bit notiz.txt]]]
puts "--- fehlerhaft mit Textdatei als Anhang"
expect "Hinweis" [dict get [cardview::content $file] html_only] 1
expect "Zitat ohne Anhang" [message::own_text $file] $good
expect "Anhang" [dict get [lindex [message::attachments $file] 0] name] notiz.txt

# --- Normal text with HTML source in the middle ---
set table "<table border=\"0\">\n<tr><td>Tarif</td><td>Preis</td></tr>\n</table>"
set mixed "Guten Tag,\n\nhier die Übersicht:\n\n$table\n\nViele Grüße"
set mixed_html "<html><body><p>Guten Tag,</p>$table<p>Viele Grüße</p></body></html>"
set mixed_good "Guten Tag,\n\nTarif   Preis\n\nViele Grüße"
foreach {charset encoding} {utf-8 8bit   utf-8 base64   iso-8859-1 quoted-printable} {
    check "Tabelle im Text, $charset, $encoding" [group alternative \
        [part text/plain $mixed $charset $encoding] \
        [part text/html $mixed_html $charset $encoding]] $mixed_good 1
}
foreach tag {</TABLE> </tr> </td> </th> </div> </span> </font> "</p >"} {
    check "nur $tag im Text" [group alternative [part text/plain "Hallo $tag Welt"] \
        [part text/html $html]] $good 1
}
# The HTML part shows a tag as text: the mail is about HTML
set about "So geht eine Tabelle:\n\n<table>\n</table>"
check "absichtliches HTML-Beispiel" [group alternative [part text/plain $about] \
    [part text/html "<p>So geht eine Tabelle:</p><p>&lt;table&gt;<br>&lt;/table&gt;</p>"]] $about 0
check "Tabelle ohne HTML-Teil" [part text/plain $mixed] $mixed 0
check "Tabelle, HTML-Teil ist leer" [group alternative [part text/plain $mixed] \
    [part text/html "<html><body><p></p></body></html>"]] $mixed 0
set links "Siehe <https://example.org> oder <a@example.org>"
check "Adressen in spitzen Klammern" [group alternative [part text/plain $links] \
    [part text/html $html]] $links 0

# A text file with HTML in it, attached: only the text of the mail decides
foreach {what text shown note} [list \
    "normaler Text"    "Hallo Jürgen" "Hallo Jürgen" 0 \
    "Tabelle im Text"  $mixed         $mixed_good    1 \
] {
    set file [mail [group mixed [group alternative [part text/plain $text] \
        [part text/html $mixed_html]] [part text/plain $table utf-8 8bit code.txt]]]
    puts "--- Textdatei mit HTML als Anhang, $what"
    expect "Hinweis" [dict get [cardview::content $file] html_only] $note
    expect "  Zitat" [message::own_text $file] $shown
}

# --- Style sheets and scripts in the text part ---
# Some senders make the text part by only removing the tags from the HTML
# part. The content of <style> and <script> then stays as text.
set css "body { margin: 0; padding: 0 }
/* Schrift für Überschriften */
.titel > a { color: #336699; font-family: Arial, sans-serif }
@media only screen and (max-width: 600px) {
    .spalte { width: 100% !important }
}"
set js "window.daten = window.daten || {};
function zaehlen(x) { window.daten.push(x); }"
# An HTML page with this in its head
proc page {head {body "<p>Schöne Grüße aus Köln</p>"}} {
    return "<!DOCTYPE html>\n<html><head>$head</head>\n<body>$body</body></html>"
}
set gap "\n\n   \n\t\n\n"
set css_page [page "<style type=\"text/css\">\n$css\n</style>"]
set stripped "$gap$css$gap    Schöne Grüße aus Köln$gap"

foreach {charset encoding} {
    utf-8 8bit   utf-8 base64   utf-8 quoted-printable   iso-8859-1 quoted-printable
} {
    check "CSS im Textteil, $charset, $encoding" [group alternative \
        [part text/plain $stripped $charset $encoding] \
        [part text/html $css_page $charset $encoding]] $good 1
}
foreach {what text head} [list \
    "Leerraum zusammengefasst" [regsub -all {\s+} $stripped " "]  "<style>$css</style>" \
    "<STYLE> groß geschrieben" $stripped                          "<STYLE>$css</STYLE >" \
    "zweiter <style>-Block"    $stripped "<style>i { top: 0 }</style><style>$css</style>" \
    "nur eine Regel"           "p {margin:0}\n\nHallo"            "<style>p {margin:0}</style>" \
    "Skript"                   "$js\n\nSchöne Grüße aus Köln"     "<script>$js</script>" \
    "Skript ohne Klammern {}"  "var kunde = 4711;\n\nHallo"       "<script>var kunde = 4711;</script>" \
] {
    check "CSS/Skript im Textteil, $what" [group alternative [part text/plain $text] \
        [part text/html [page $head]]] $good 1
}
check "CSS im Textteil, HTML in related" [group alternative [part text/plain $stripped] \
    [group related [part text/html $css_page] [part image/png xx utf-8 base64 bild.png]]] $good 1

# CSS that is there on purpose: the text part stays
set example "Hallo Jürgen,\n\nso geht es:\n\n$css\n\nViele Grüße"
check "CSS-Beispiel, reine Textmail" [part text/plain $example] $example 0
check "CSS-Beispiel, HTML-Teil ohne <style>" [group alternative [part text/plain $example] \
    [part text/html $html]] $example 0
check "CSS-Beispiel, anderer <style>-Block" [group alternative [part text/plain $example] \
    [part text/html [page "<style>p.MsoNormal { margin: 0cm }</style>"]]] $example 0
# The HTML part has the same rules, but also shows them to the reader
check "CSS-Beispiel, auch im HTML-Teil sichtbar" [group alternative [part text/plain $example] \
    [part text/html [page "<style>$css</style>" \
        "<p>so geht es:</p><pre>[string map {> &gt;} $css]</pre>"]]] $example 0
check "CSS im Textteil, HTML-Teil ist leer" [group alternative [part text/plain $example] \
    [part text/html [page "<style>$css</style>" ""]]] $example 0
check "HTML-Teil mit <style>, Textteil in Ordnung" [group alternative \
    [part text/plain "Hallo; {Jürgen}"] [part text/html $css_page]] "Hallo; {Jürgen}" 0

# An attached style sheet says nothing about the text part
set file [mail [group mixed [group alternative [part text/plain "Hallo Jürgen"] \
    [part text/html $css_page]] [part text/plain $css utf-8 8bit stil.txt]]]
puts "--- CSS-Datei als Anhang"
expect "kein Hinweis" [dict get [cardview::content $file] html_only] 0
expect "  Zitat" [message::own_text $file] "Hallo Jürgen"

# --- Empty text part: only white space or invisible characters ---
# The smallest mail of this kind, written out. The boundary comes from a
# real newsletter: "=", "?" and ":" in it are special in many programs.
set boundary "0bIA4xloVl67=_?:"
set newsletter [encoding convertto utf-8 "Content-Type: multipart/alternative; boundary=\"$boundary\"

--$boundary
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: 8bit



--$boundary
Content-Type: text/html; charset=utf-8
Content-Transfer-Encoding: 8bit

$html

--$boundary--
"]
check "Newsletter mit leerem Textteil" $newsletter $good 1

# Everything that counts as empty. base64, so nothing gets lost on the way.
foreach {what blank} [list \
    "Leerzeichen und Tabs"      "  \n\t\n   \n" \
    "Zeilenenden CRLF"          "\r\n\r\n  \r\n" \
    "geschützte Leerzeichen"    "\u00a0\u00a0\n\u00a0" \
    "U+200B"                    "\u200b" \
    "U+200C"                    "\u200c\u200c" \
    "U+200D"                    "\u200d" \
    "U+FEFF"                    "\ufeff" \
    "alles gemischt"            "\ufeff\n \u00a0\u200c\u200b \n\n\u200d\u00a0\n" \
] {
    check "leerer Textteil, $what" [group alternative [part text/plain $blank utf-8 base64] \
        [part text/html $html]] $good 1
}
check "leerer Textteil, U+00A0 in iso-8859-1" [group alternative \
    [part text/plain "\u00a0\n\u00a0" iso-8859-1 quoted-printable] [part text/html $html]] $good 1
check "leerer Textteil, eingebettetes Bild" [group alternative [part text/plain "\n \n"] \
    [group related [part text/html $html] [part image/png xx utf-8 base64 bild.png]]] $good 1

# mshow also prints attached text files: they do not fill the text part
foreach {what blank} [list "Leerzeilen" "\n\n" "U+200C" "\u200c\u00a0"] {
    set file [mail [group mixed [group alternative [part text/plain $blank] [part text/html $html]] \
        [part text/plain ANHANG utf-8 8bit notiz.txt]]]
    puts "--- leerer Textteil ($what), Textdatei als Anhang"
    expect "Karte" [string match "$good*" [message::body $file]] 1
    expect "  Hinweis" [dict get [cardview::content $file] html_only] 1
    expect "  Zitat" [message::own_text $file] $good
}

# One visible character is enough: the text part stays. Without an HTML
# version there is nothing better to show. (Not with "check": drafts and
# templates keep empty lines at the start on purpose.)
foreach {what content text} [list \
    "Leerzeilen vor dem Text" [group alternative [part text/plain "\n\n\u00a0\nHallo"] \
                                  [part text/html $html]] "\u00a0\nHallo" \
    "nur ein Punkt"           [group alternative [part text/plain "\n.\n"] [part text/html $html]] . \
    "leere Textmail"          [part text/plain "\n \n"] " " \
] {
    set file [mail $content]
    puts "--- $what"
    expect "Karte" [message::body $file] $text
    expect "  kein Hinweis" [dict get [cardview::content $file] html_only] 0
    expect "  Zitat" [message::own_text $file] $text
}
set file [mail [group mixed [part text/plain "\n \n"] [part text/html $html utf-8 8bit seite.html]]]
puts "--- leerer Textteil, HTML-Datei als Anhang"
expect "kein Hinweis" [dict get [cardview::content $file] html_only] 0
expect "  Zitat" [string trim [message::own_text $file]] ""

# --- Everything else stays as it was ---
check "normale Mail" [group alternative [part text/plain "Hallo Jürgen"] [part text/html $html]] \
    "Hallo Jürgen" 0
check "nur HTML" [part text/html $html] $good 1
set example "Hallo,\n\nso beginnt eine Seite:\n<!DOCTYPE html>\n<html>\n</html>"
check "HTML-Beispiel im Text" [group alternative [part text/plain $example] [part text/html $html]] \
    $example 0
check "Textmail mit HTML-Beispiel" [part text/plain $example] $example 0
check "reine Textmail beginnt mit <html" [part text/plain $source] $source 0
check "ähnliches Wort <htmlfoo>" [group alternative [part text/plain "<htmlfoo> geht"] \
    [part text/html $html]] "<htmlfoo> geht" 0

# An HTML file as attachment is no HTML part, wherever it is
foreach {what content} [list \
    "neben dem Text"    [group mixed [part text/plain $source] [part text/html $html utf-8 8bit seite.html]] \
    "neben der Gruppe"  [group mixed [group alternative [part text/plain $source]] \
                            [part text/html $html utf-8 8bit seite.html]] \
    "in der Gruppe"     [group alternative [part text/plain $source] \
                            [part text/html $html utf-8 8bit seite.html]] \
] {
    set file [mail $content]
    puts "--- HTML-Datei als Anhang, $what"
    expect "Quellcode bleibt" [string match "$source*" [message::body $file]] 1
    expect "  kein Hinweis" [dict get [cardview::content $file] html_only] 0
    expect "  Zitat" [message::own_text $file] $source
}

# --- Decrypted mails: the same from bytes instead of a file ---
puts "--- entschlüsselt"
set bytes [group alternative [part text/plain $source] [part text/html $html]]
expect "Karte" [message::plain_body $bytes] $good
expect "  Zitat" [message::own_text "" 0 $bytes] $good
set bytes [group alternative [part text/plain $mixed] [part text/html $mixed_html]]
expect "Tabelle im Text: Karte" [message::plain_body $bytes] $mixed_good
expect "  Zitat" [message::own_text "" 0 $bytes] $mixed_good
set bytes [encoding convertto utf-8 [group alternative [part text/plain $stripped utf-8 base64] \
    [part text/html $css_page utf-8 base64]]]
expect "CSS im Textteil: Karte" [message::plain_body $bytes] $good
expect "  Zitat" [message::own_text "" 0 $bytes] $good
expect "leerer Textteil: Karte" [message::plain_body $newsletter] $good
expect "  Zitat" [message::own_text "" 0 $newsletter] $good

# --- Huge gaps from w3m: centered text and wide tables (data/unindent.awk) ---
set pixel "<img src=\"https://example.org/pixel.gif\" width=\"1\" height=\"1\">"
set centered "<table width=\"100%\"><tr><td align=\"center\"><table width=\"600\"><tr><td>
<h1 align=\"center\">Rechnung</h1><p>Guten Tag Jürgen,</p>
<ul><li>Domain<ul><li>Laufzeit</li></ul></li><li>Postfach</li></ul>
<pre>if (a) {\n    b();\n}</pre></td></tr></table></td></tr></table>$pixel"
set centered_good "Rechnung\n\nGuten Tag Jürgen,\n\n• Domain\n    □ Laufzeit\n• Postfach\n\nif (a) {\n    b();\n}\n\n*"
check "zentriert mit Zählpixel, nur HTML" [part text/html $centered] $centered_good 1
check "zentriert mit Zählpixel, HTML im Textteil" [group alternative \
    [part text/plain $mixed] [part text/html $centered]] $centered_good 1
expect "zentriert, entschlüsselt" [message::plain_body \
    [part text/html $centered]] $centered_good
# The pixel directly below the text, without an empty line
check "Zählpixel im selben Block" [part text/html "<center>Hallo Welt</center>$pixel"] \
    "Hallo Welt\n*" 1
check "Tabelle über die ganze Breite" [part text/html "<table width=\"100%\">
<tr><td>Tarif</td><td>Preis</td></tr><tr><td>Basis</td><td>4,90 EUR</td></tr></table>"] \
    "Tarif   Preis\nBasis   4,90 EUR" 1
check "kleine Einrückung bleibt" [part text/html "<pre>a\n        b          c</pre>"] \
    "a\n        b          c" 1
set wide "Hallo\n[string repeat { } 160]Köln[string repeat { } 50]Kiel"
check "Textmail mit vielen Leerzeichen" [part text/plain $wide] $wide 0

# --- "Open in browser" depends only on the HTML part, not on the shown text ---
puts "--- Im Browser öffnen"
foreach {what content part} [list \
    "Textteil wird angezeigt"   [group alternative [part text/plain Hallo] [part text/html $html]] 3 \
    "HTML in related"           [group alternative [part text/plain Hallo] \
        [group related [part text/html $html] [part image/png xx utf-8 base64 bild.png]]] 4 \
    "Typ groß geschrieben"      [group alternative [part Text/Plain Hallo] [part Text/HTML $html]] 3 \
    "Textteil ist kaputt"       [group alternative [part text/plain $stripped] [part text/html $css_page]] 3 \
    "kein HTML-Teil"            [part text/plain Hallo] "" \
] {
    expect $what [browser::html_part [mail $content]] $part
}

# --- No additional programs for normal mails ---
puts "--- Aufwand"
set file [mail [group alternative [part text/plain "Hallo"] [part text/html $html]]]
set calls 0
trace add execution message::show enter {incr ::calls ;#}
trace add execution message::part_list enter {incr ::calls ;#}
message::text $file
expect "normale Mail: nur ein mshow" $calls 1
set file [mail [group alternative [part text/plain "Hallo ;-) Tee; Kaffee"] [part text/html $css_page]]]
set calls 0
message::text $file
expect "auch mit Smiley und Semikolon" $calls 1

# --- Without w3m: like a mail that has only HTML today ---
puts "--- ohne w3m"
set syscheck::found(w3m) 0     ;# as if it was not installed
toolconf::write_mblaze
check "ohne w3m" [group alternative [part text/plain $source] [part text/html $html]] "" 1
check "ohne w3m, leerer Textteil" $newsletter "" 1
# Partly readable text must not get lost
check "ohne w3m, Tabelle im Text" [group alternative [part text/plain $mixed] \
    [part text/html $mixed_html]] $mixed 0
check "ohne w3m, CSS im Text" [group alternative [part text/plain $example] \
    [part text/html $css_page]] $example 0

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
