#!/usr/bin/env tclsh
# KielMail - test of mails with HTML source in the text part
# (DESIGN.md, section 5; message::html_in_plain). Runs without a window.
# Uses a temporary home folder, only addresses at example.org, sends nothing.
# Usage: tclsh tests/htmlsourcetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] htmlsourcetest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads gpg cardview attach outgoing reply send forward folderops drafts templates} {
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
    # The preview has everything on one line
    expect "  Vorschau" [threads::preview $file] [string trim [regsub -all {\s+} $text " "]]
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

# --- No additional programs for normal mails ---
puts "--- Aufwand"
set file [mail [group alternative [part text/plain "Hallo"] [part text/html $html]]]
set calls 0
trace add execution message::show enter {incr ::calls ;#}
trace add execution message::part_list enter {incr ::calls ;#}
message::text $file
expect "normale Mail: nur ein mshow" $calls 1

# --- Without w3m: like a mail that has only HTML today ---
puts "--- ohne w3m"
set syscheck::found(w3m) 0     ;# as if it was not installed
toolconf::write_mblaze
check "ohne w3m" [group alternative [part text/plain $source] [part text/html $html]] "" 1

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
