#!/usr/bin/env tclsh
# KielMail - test of lib/browser.tcl ("Open in browser"): charset,
# conversion to UTF-8 and making refresh and <link> harmless.
# Runs without a window. Opens no browser. Needs iconv.
# Usage: tclsh tests/browsertest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] browsertest-home-[pid]]
file mkdir $home
set env(HOME) $home
foreach module {settings i18n mime browser} {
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
# 1 if the HTML still contains a working refresh or <link>, else 0
proc dangerous {html} {
    expr {[regexp -nocase {http-equiv|<link\M} $html]}
}

# --- http-equiv in many spellings: none of them may stay ---
set url https://example.org/zaehler
foreach {what html} [list \
    "normal"                     "<meta http-equiv=\"refresh\" content=\"0;url=$url\">" \
    "Großbuchstaben"             "<META HTTP-EQUIV=\"REFRESH\" CONTENT=\"0;URL=$url\">" \
    "gemischte Schreibung"       "<Meta Http-Equiv=\"Refresh\" content=\"0;url=$url\">" \
    "ohne Anführungszeichen"     "<meta http-equiv=refresh content=0;url=$url>" \
    "einfache Anführungszeichen" "<meta http-equiv='refresh' content='0;url=$url'>" \
    "Leerzeichen um ="           "<meta http-equiv = \"refresh\" content = \"0;url=$url\">" \
    "Attribut an zweiter Stelle" "<meta content=\"0;url=$url\" http-equiv=\"refresh\">" \
    "Schrägstrich statt Leerzeichen" "<meta/http-equiv=refresh content=0;url=$url>" \
    "Zeilenumbruch im Tag"       "<meta\n  content=\"0;url=$url\"\n  http-equiv=\"refresh\">" \
] {
    set out [browser::neutralize $html]
    expect "http-equiv entfernt: $what" [dangerous $out] 0
    expect "durch Ersatz-Attribut: $what" [regexp -nocase {data-kielmail-removed} $out] 1
}
# The rest of the tag stays as it is
expect "Rest bleibt" [browser::neutralize {<meta http-equiv="refresh" content="5">}] \
    {<meta data-kielmail-removed="refresh" content="5">}

# --- <link rel="dns-prefetch"> and <link rel="preconnect"> ---
foreach {what html} {
    "dns-prefetch"           {<link rel="dns-prefetch" href="//example.org">}
    "preconnect"             {<LINK REL=preconnect HREF=https://example.org>}
    "Entität im rel-Wert"    {<link rel="pre&#99;onnect" href="https://example.org">}
    "Schrägstrich"           {<link/rel=preconnect href=https://example.org>}
} {
    set out [browser::neutralize $html]
    expect "link entfernt: $what" [dangerous $out] 0
}
expect "link wird unbekanntes Tag" [browser::neutralize {<link rel="preconnect">}] \
    {<kielmail-removed-link rel="preconnect">}
expect "<a> und <linkfoo> bleiben" [browser::neutralize {<a href="x">Link</a><links>}] \
    {<a href="x">Link</a><links>}

# --- Content-Security-Policy in front of the HTML ---
expect "ohne Bilder: alles gesperrt" [regexp {default-src 'none'} [browser::head 0]] 1
expect "ohne Bilder: default-src sperrt auch Skripte" [regexp {script-src} [browser::head 0]] 0
expect "mit Bildern: Skripte gesperrt" [regexp {content="script-src 'none'"} [browser::head 1]] 1
expect "mit Bildern: Bilder erlaubt" [regexp {default-src|img-src} [browser::head 1]] 0
expect "immer UTF-8" [string match {<meta charset="utf-8">*} [browser::head 1]] 1

# --- charset ---
expect "Zeichensatz aus dem Kopf" [browser::charset "Content-Type: text/html; charset=\"ISO-8859-1\"\n" ""] ISO-8859-1
expect "Zeichensatz aus dem HTML" [browser::charset "Content-Type: text/html\n" {<head><meta charset="windows-1252">}] windows-1252
expect "Zeichensatz aus altem meta" [browser::charset "" {<meta http-equiv="Content-Type" content="text/html; charset=iso-8859-15">}] iso-8859-15
expect "kein Zeichensatz" [browser::charset "" "<p>Hallo</p>"] ""

# --- conversion to UTF-8 ---
set text "<p>Grüße aus Kiel</p>"
expect "UTF-8" [browser::to_utf8 [encoding convertto utf-8 $text] utf-8] $text
expect "ISO-8859-1" [browser::to_utf8 [encoding convertto iso8859-1 $text] ISO-8859-1] $text
expect "ohne Zeichensatz, gültiges UTF-8" [browser::to_utf8 [encoding convertto utf-8 $text] ""] $text
expect "ohne Zeichensatz, kein UTF-8" [browser::to_utf8 [encoding convertto cp1252 $text] ""] $text

# UTF-16 and UTF-32: on the byte level "http-equiv" is not there,
# after the conversion it is, and neutralize finds it.
set refresh "<meta http-equiv=\"refresh\" content=\"0;url=$url\">"
foreach charset {UTF-16LE UTF-16 UTF-32BE} {
    # The test data as bytes in that charset (iconv, binary safe)
    set bytes [mime::feed [list iconv -f UTF-8 -t $charset] [encoding convertto utf-8 $refresh]]
    expect "$charset: auf Byte-Ebene unsichtbar" [regexp -nocase http-equiv $bytes] 0
    set html [browser::to_utf8 $bytes $charset]
    expect "$charset: umgewandelt" $html $refresh
    expect "$charset: danach entfernt" [dangerous [browser::neutralize $html]] 0
}

# ISO-2022-JP: an escape sequence in the middle of the word
set bytes "<meta http\x1b(B-equiv=\"refresh\" content=\"0;url=$url\">"
expect "ISO-2022-JP: auf Byte-Ebene unsichtbar" [regexp -nocase http-equiv $bytes] 0
expect "ISO-2022-JP: danach entfernt" [dangerous [browser::neutralize [browser::to_utf8 $bytes ISO-2022-JP]]] 0

# Unknown charset: error, the mail is not opened
expect "unbekannter Zeichensatz" [catch {browser::to_utf8 "<p>x</p>" x-gibtesnicht} err] 1
expect "Meldung" $err "Unbekannter Zeichensatz: x-gibtesnicht"
expect "leerer Teil" [browser::to_utf8 "" utf-8] ""

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
