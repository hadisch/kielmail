#!/usr/bin/env tclsh
# KielMail - test of the header functions in lib/mime.tcl (no window).
# Usage: tclsh tests/mimetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
source -encoding utf-8 [file join $root lib mime.tcl]

set failed 0
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what: got \"$result\", expected \"$expected\""
        incr ::failed
    }
}

# Decode encoded words again, to compare with the original text
proc decode {header} {
    set text ""
    foreach {- b64} [regexp -all -inline {=\?UTF-8\?B\?([^?]*)\?=} $header] {
        append text [encoding convertfrom utf-8 [binary decode base64 $b64]]
    }
    return $text
}

expect "ASCII stays as it is"   [mime::encode_header "Hello world"] "Hello world"
expect "umlauts are encoded"    [mime::encode_header "Grüße"] "=?UTF-8?B?R3LDvMOfZQ==?="
set long "Jahreshauptversammlung 2027 – Einladung und Tagesordnung für alle Mitglieder"
set enc [mime::encode_header $long]
expect "long text decodes back" [decode $enc] $long
set max 0
foreach word $enc {
    if {[string length $word] > $max} { set max [string length $word] }
}
expect "no encoded word over 75 characters" [expr {$max <= 75}] 1
expect "only ASCII in the header" [mime::is_ascii $enc] 1
# Emojis come from outside as 4 UTF-8 bytes; Tcl 8.6 keeps them as two
# halves. Put them at every position, so some fall on a split point:
# no encoded word may contain a broken half (bytes "ed a0".."ed bf").
set emoji [encoding convertfrom utf-8 [binary format H* f09f9880]]
set broken 0
set wrong 0
for {set n 0} {$n < 50} {incr n} {
    set s "[string repeat x $n]${emoji}Gruß $emoji vom Kassenwart $emoji$emoji$emoji"
    set enc [mime::encode_header $s]
    foreach {- b64} [regexp -all -inline {=\?UTF-8\?B\?([^?]*)\?=} $enc] {
        binary scan [binary decode base64 $b64] H* hex
        if {[regexp {ed[ab][0-9a-f]} $hex]} { incr broken }
    }
    if {[decode $enc] ne $s} { incr wrong }
}
expect "emojis never split" $broken 0
expect "emojis decode back" $wrong 0

expect "address without name"   [mime::address "" a@b.de] "a@b.de"
expect "ASCII name quoted"      [mime::address "Dieter S." a@b.de] {"Dieter S." <a@b.de>}
expect "quote in name escaped"  [mime::address {Max "Mo" M} a@b.de] {"Max \"Mo\" M" <a@b.de>}
expect "umlaut name decodes"    [decode [mime::address "Jörg" a@b.de]] "Jörg"
expect "date in English"        [regexp {^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), \d\d (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d{4} \d\d:\d\d:\d\d [+-]\d{4}$} [mime::date]] 1
expect "message id"             [regexp {^<[0-9.]+@b\.de>$} [mime::message_id a@b.de]] 1

# mime::feed with more than 64 KB: iconv answers while it reads.
# Before the fix this hung for ever (HTML mail in the browser).
set big [string repeat "<p>Hallo Welt</p>\n" 10000]
expect "feed 180 KB through iconv" [expr {[mime::feed [list iconv -f UTF-8 -t UTF-8] $big] eq $big}] 1
expect "feed output larger than input" [string length [mime::feed [list iconv -f UTF-8 -t UTF-16LE] $big]] [expr {2 * [string length $big]}]
expect "feed program ends early" [mime::feed [list head -c 5] $big] "<p>Ha"
mime::feed [list false] $big
expect "feed reports failure" $mime::failed 1

puts [expr {$failed ? "\n$failed Fehler" : "\nAlle Tests bestanden"}]
exit [expr {$failed > 0}]
