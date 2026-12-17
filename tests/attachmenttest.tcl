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
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads mailops reply send folderops attach cardview} {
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

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
