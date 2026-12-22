#!/usr/bin/env tclsh
# KielMail - test of the names of attachments (lib/message.tcl and
# lib/attach.tcl). The names come from strangers: an encoded one must not
# hide the type of a file.
# Runs without a window, in a temporary home folder. Opens nothing.
# Usage: tclsh tests/attachmenttest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] attachmenttest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads mailops reply send folderops attach cardview browser mailfile} {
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

# A mail with a text and one attachment per header block; returns its path
proc mail {args} {
    set text "From: a@example.net\nSubject: Test\nMIME-Version: 1.0\n"
    append text "Content-Type: multipart/mixed; boundary=\"G\"\n\n"
    append text "--G\nContent-Type: text/plain\n\nHallo\n"
    set n 0
    foreach headers $args {
        append text "--G\n$headers\n\nInhalt [incr n]\n"
    }
    append text "--G--\n"
    set file [file join $::home mail]
    set fd [open $file wb]
    puts -nonewline $fd $text
    close $fd
    return $file
}
# Header block of an attachment with this parameter for the name
proc part {name} {
    return "Content-Type: application/octet-stream\nContent-Disposition: attachment; $name"
}
# The bytes of a file
proc read_bytes {file} {
    set fd [open $file rb]
    set bytes [read $fd]
    close $fd
    return $bytes
}
# Part numbers and names, from the file and from the bytes (as for a
# decrypted mail); both must be the same
proc names {file} {
    set result [lmap entry [message::attachments $file] {
        list [dict get $entry part] [dict get $entry name]}]
    expect "  aus dem Speicher gleich" [lmap entry [message::plain_attachments [read_bytes $file]] {
        list [dict get $entry part] [dict get $entry name]}] $result
    return $result
}

# --- Names encoded like header texts (RFC 2047, Outlook and Gmail) ---
expect "Umlaut, zwei Stücke" [names [mail [part \
    {filename="=?UTF-8?B?w5xiZXI=?= =?UTF-8?B?c2ljaHQucGRm?="}]]] {{3 Übersicht.pdf}}
expect "ISO-8859-1" [names [mail [part {filename="=?ISO-8859-1?Q?=DCber=2Epdf?="}]]] {{3 Über.pdf}}
expect "RFC 2231 wie bisher" [names [mail [part {filename*=UTF-8''%C3%9Cber.pdf}]]] {{3 Über.pdf}}
expect "normaler Name" [names [mail [part {filename="plan.pdf"}]]] {{3 plan.pdf}}
foreach name {
    "=?UTF-8?Q?Rechnung=2Edesktop?="
    "=?UTF-8?B?UmVjaG51bmcuZGVza3RvcA==?="
    "Rechnung.=?UTF-8?Q?desktop?="
    "=?x-unbekannt?Q?Rechnung.desktop?="
    "=?x-unbekannt?B?UmVjaG51bmcuZGVza3RvcA==?="
    "=?x-unbekannt?B?ab/cd?="
} {
    set found [lindex [names [mail [part "filename=\"$name\""]]] 0 1]
    expect "nicht zu öffnen: $name" [attach::is_risky [attach::safe_name $found]] 1
}
expect "pdf bleibt erlaubt" [attach::is_risky "Übersicht.pdf"] 0

# --- A line break in a name must not add or hide an attachment ---
# Encoded text that looks like a line of "mshow -t"
proc fake {number} {
    return "x%22%0A%20%20%20%20${number}:%20text/html%20size=5%20name=%22falsch.txt"
}
set real "x\"\n    %d: text/html size=5 name=\"falsch.txt"
# number: what the forged line claims to be; the real attachments are 3 and 4
foreach number {3 4 5 9} {
    set one "filename*=UTF-8''[fake $number]"
    expect "falsche Nummer $number, letzter Anhang" [names [mail [part {filename="plan.pdf"}] [part $one]]] \
        [list {3 plan.pdf} [list 4 [string map {\n " "} [format $real $number]]]]
    expect "falsche Nummer $number, erster Anhang" [names [mail [part $one] [part {filename="plan.pdf"}]]] \
        [list [list 3 [string map {\n " "} [format $real $number]]] {4 plan.pdf}]
}
expect "wie =0A kodiert" [names [mail [part {filename="=?UTF-8?Q?x=22=0A__9:_text/html_size=3D5_name=3D=22y?="}] [part {filename="plan.pdf"}]]] \
    {{3 {x"   9: text/html size=5 name="y}} {4 plan.pdf}}
expect "nur ein Umbruch" [names [mail [part "filename*=UTF-8''plan%0D%0A.pdf"]]] {{3 {plan .pdf}}}
set file [mail [part "filename*=UTF-8''[fake 9]"] [part {filename="plan.pdf"}]]
expect "richtiger Inhalt" [exec mshow -O $file 4] "Inhalt 2"
expect "kein falscher HTML-Teil" [browser::html_part $file] ""
expect "Größe" [dict get [lindex [message::attachments $file] 0] size] [dict get [lindex [message::attachments $file] 1] size]
# CRLF in the file, and an attachment inside of an attached mail
set file [mail [part "filename*=UTF-8''a%0Ab.pdf"] \
    "Content-Type: message/rfc822\n\nSubject: innen\nContent-Type: application/pdf; name=\"innen.pdf\"" [part {filename="c.pdf"}]]
set bytes [string map {\n \r\n} [read_bytes $file]]
set fd [open $file wb]; puts -nonewline $fd $bytes; close $fd
expect "CRLF, Mail in der Mail" [names $file] {{3 {a b.pdf}} {5 innen.pdf} {6 c.pdf}}
# Many parts: never hang for long
set blocks [lrepeat 1000 [part "filename*=UTF-8''a%0Ab.pdf"]]
set file [mail {*}$blocks]
set start [clock milliseconds]
set count [llength [message::attachments $file]]
set time [expr {[clock milliseconds] - $start}]
expect "1000 Anhänge mit Umbruch: höchstens 3 s ($time ms, $count gezeigt)" [expr {$time < 3000}] 1

# --- Names mshow leaves empty: the attachment must still be there ---
set long "filename=\"=?UTF-8?Q?[string repeat =C3=BC 150].desktop?=\""
foreach {what parameter} [list "zu lang für mshow" $long "leer" {filename=""}] {
    set file [mail [part {filename="a.pdf"}] [part $parameter] [part {filename="b.pdf"}]]
    expect "$what: wird aufgeführt" [names $file] {{3 a.pdf} {4 {}} {5 b.pdf}}
    # Next to a forged name the list is read part by part
    expect "  auch einzeln gelesen" [names [mail [part $parameter] [part "filename*=UTF-8''a%0Ab.pdf"]]] \
        {{3 {}} {4 {a b.pdf}}}
}
expect "  heißt Anhang" [attach::safe_name ""] Anhang
expect "  wird nur gespeichert" [attach::is_risky [attach::safe_name ""]] 1
expect "Teil ohne Namen ist kein Anhang" [names [mail "Content-Type: text/plain" [part "filename*=UTF-8''a%0Ab.pdf"]]] {{4 {a b.pdf}}}

# --- "~" at the start: the home folder of a user for Tcl 8.6 ---
expect "Tilde am Anfang" [attach::safe_name "~plan.pdf"] _plan.pdf
expect "  auch hinter Punkten und Pfad" [attach::safe_name "../ .~root"] _root
expect "  sonst bleibt sie" [attach::safe_name "Plan~1.pdf"] Plan~1.pdf
set file [mail [part {filename="~plan.pdf"}]]
set target [attach::unique $home [attach::safe_name [lindex [names $file] 0 1]]]
expect "  speichern gelingt" [catch {attach::write_part $file 3 $target}] 0
expect "  liegt im gewählten Ordner" [file exists $home/_plan.pdf] 1
expect "Name einer eigenen Datei" [attach::file_name "/tmp/~plan.pdf"] ~plan.pdf

# --- Characters that change the direction of the text ---
expect "U+202E entfernt" [attach::safe_name "\u202egnp.exe"] gnp.exe
expect "  mitten im Namen" [attach::safe_name "Bild\u202egnp.exe"] Bildgnp.exe
expect "  andere Richtungszeichen" [attach::safe_name "a\u200f\u2066b\u2069\u061c.pdf"] ab.pdf
expect "  Punkt dahinter wird entfernt" [attach::safe_name "\u202e.bashrc"] bashrc
expect "  nur Richtungszeichen" [attach::safe_name "\u202e"] Anhang
# As it arrives in a mail, encoded
set found [lindex [names [mail [part "filename*=UTF-8''%E2%80%AEgnp.exe"]]] 0 1]
expect "  aus einer Mail" [attach::safe_name $found] gnp.exe
expect "  wird nicht geöffnet" [attach::is_risky [attach::safe_name $found]] 1

# --- Suggested name when a mail is saved (lib/mailfile.tcl) ---
foreach {subject name} {
    "Rechnung 03/2026"   "Rechnung 03-2026"
    "C:\\Temp"           "C:-Temp"
    "../../etc/passwd"   "-..-etc-passwd"
    "Hallo Jürgen"       "Hallo Jürgen"
    ""                   "Nachricht"
} {
    expect "Betreff \"$subject\"" [mailfile::suggested_name $subject] $name
}

# --- Long names: counted in bytes, and the ending stays ---
proc bytes {text} { return [string length [encoding convertto utf-8 $text]] }
set smile [encoding convertfrom utf-8 [binary format H* f09f9880]]
foreach {what name ending} [list \
    "Umlaute" "[string repeat ü 250].pdf" .pdf \
    "Emojis" "[string repeat $smile 100].pdf" .pdf \
    "Emojis, ein Byte versetzt" "a[string repeat $smile 100].pdf" .pdf \
    "ausführbar" "[string repeat a 300].desktop" .desktop \
    "sehr lange Endung" "a.[string repeat ü 250]" "" \
    "ohne Endung" [string repeat ü 250] ""] {
    set safe [attach::safe_name $name]
    expect "$what: höchstens 200 Bytes" [expr {[bytes $safe] <= 200}] 1
    expect "  nicht unnötig kurz" [expr {[bytes $safe] >= 190}] 1
    expect "  Endung" [string match "*$ending" $safe] 1
    # The name must be usable, also with " (2)"; no half characters
    close [open [attach::unique $home $safe] w]
    set second [attach::unique $home $safe]
    expect "  Datei lässt sich anlegen" [catch {close [open $second w]}] 0
    expect "  keine halben Zeichen" [encoding convertfrom utf-8 [encoding convertto utf-8 $safe]] $safe
    expect "  zweimal bereinigt ist gleich" [attach::safe_name $safe] $safe
}
expect "langer ausführbarer Name wird nicht geöffnet" \
    [attach::is_risky [attach::safe_name "[string repeat a 300].desktop"]] 1
expect "kurzer Name bleibt" [attach::safe_name "Übersicht 2026.pdf"] "Übersicht 2026.pdf"
expect "genau 200 Bytes bleiben" [attach::safe_name "[string repeat ü 98].pdf"] "[string repeat ü 98].pdf"

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
