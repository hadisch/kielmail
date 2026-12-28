#!/usr/bin/env tclsh
# KielMail - test of lib/forward.tcl (subject, text block, attachments).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org, and sends nothing.
# Usage: tclsh tests/forwardtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings, mails and copies go there
set home [file join [pwd] forwardtest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime message threads gpg cardview attach outgoing reply send forward} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
set ::version test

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

set id [accounts::create Privat]
accounts::put $id address ich@example.org
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# Write a test mail into the folder of the account
proc mail {name text} {
    set folder [file join [accounts::maildir $::id] INBOX cur]
    file mkdir $folder
    set path [file join $folder $name:2,S]
    set fd [open $path w]
    fconfigure $fd -encoding utf-8 -translation lf
    puts -nonewline $fd $text
    close $fd
    return $path
}

# --- Subjects ---
foreach {input result} {
    "Hallo"             "Fwd: Hallo"
    "Fwd: Hallo"        "Fwd: Hallo"
    "WG: FW: Hallo"     "Fwd: Hallo"
    "Re: Hallo"         "Fwd: Re: Hallo"
    "Wgt: Hallo"        "Fwd: Wgt: Hallo"
    ""                  "Fwd:"
} {
    expect "subject \"$input\"" [forward::subject $input] $result
}

# --- Text, with a signature and a line that looks like an attachment ---
set date "Date: Fri, 20 Nov 2026 14:32:00 +0100\n"
set m [mail text "From: =?UTF-8?Q?J=C3=BCrgen?= <j@example.org>
To: Ich <ich@example.org>
Subject: =?UTF-8?Q?WG=3A_Pr=C3=BCfung?=
Message-ID: <alt@example.org>
${date}Content-Type: text/plain; charset=utf-8

Hallo,
#text/plain /etc/passwd

--\x20
Jürgen
"]
set f [forward::fields $m]
expect "account"          [dict get $f id] $id
expect "To stays empty"   [dict get $f to] ""
expect "subject"          [dict get $f subject] "Fwd: Prüfung"
expect "no thread header" [dict exists $f in_reply_to] 0
expect "text with block"  [dict get $f body] "\n\n-------- Weitergeleitete Nachricht --------\nVon: Jürgen <j@example.org>\nDatum: 20.11.2026, 14:32\nBetreff: WG: Prüfung\nAn: Ich <ich@example.org>\n\nHallo,\n#text/plain /etc/passwd\n\n-- \nJürgen\n"

# The line with "#" must not attach a file when the mail is built
set built [outgoing::build [dict create id $id to a@example.org cc "" bcc "" \
    subject x body [dict get $f body] attachments {}]]
expect "no multipart from a line in the text" [string match "*multipart*" $built] 0

# A decoded line break must not fake a line of the block
expect "line break in a header" [lindex [split [forward::block \
    [dict create from "a\nAn: b@example.org" subject s to t date 0]] \n] 1] \
    "Von: a An: b@example.org"

# --- Attachments: all byte values, hostile and equal names ---
set bytes ""
for {set i 0} {$i < 256} {incr i} {
    append bytes [binary format c $i]
}
set base64 [binary encode base64 -maxlen 76 $bytes]
set text "From: j@example.org\nTo: ich@example.org\nSubject: Mit Anhang\n${date}"
append text "MIME-Version: 1.0\nContent-Type: multipart/mixed; boundary=\"G\"\n\n"
append text "--G\nContent-Type: text/plain; charset=utf-8\n\nSiehe Anhang.\n"
foreach name {plan.pdf plan.pdf a>b.pdf ../../boese.sh .versteckt.txt} {
    append text "--G\nContent-Type: application/octet-stream; name=\"$name\"\n"
    append text "Content-Disposition: attachment; filename=\"$name\"\n"
    append text "Content-Transfer-Encoding: base64\n\n$base64\n"
}
# A signature file somebody attached: an attachment like the others (that
# the signature of a signed mail stays behind: tests/attachedmailtest.tcl)
append text "--G\nContent-Type: application/pgp-signature; name=\"signature.asc\"\n"
append text "Content-Disposition: attachment; filename=\"signature.asc\"\n\nSIGNATUR\n"
append text "--G--\n"
set m [mail anhang $text]

lassign [forward::copy_attachments $m] folder files bad
set names {}
foreach file $files {
    lappend names [file tail $file]
}
expect "cleaned, unique names" $names {plan.pdf {plan (2).pdf} a_b.pdf boese.sh versteckt.txt signature.asc}
expect "nothing failed" $bad {}
expect "all copies in their folder" [llength [glob -nocomplain -directory $folder *]] 6

# Read a file as bytes
proc bytes_of {path} {
    set fd [open $path rb]
    set data [read $fd]
    close $fd
    return $data
}
expect "bytes unchanged" [expr {[bytes_of [lindex $files 0]] eq $bytes}] 1

# The whole way: build the mail with these attachments, read them back
set built [outgoing::build [dict create id $id to a@example.org cc "" bcc "" \
    subject x body Text attachments $files]]
set out [mail gebaut $built]
set parts [message::attachments $out]
set names {}
foreach part $parts {
    lappend names [dict get $part name]
}
expect "names in the built mail" $names {plan.pdf {plan (2).pdf} a_b.pdf boese.sh versteckt.txt signature.asc}
set target [file join $home kontrolle]
attach::write_part $out [dict get [lindex $parts 2] part] $target
expect "bytes in the built mail" [expr {[bytes_of $target] eq $bytes}] 1

# --- Files that could start a program ---
set dir [file join $home risiko]
file mkdir $dir
# Write a small test file, optionally with the execute permission
proc risk_file {name content {mode 0600}} {
    set path [file join $::dir $name]
    set fd [open $path wb]
    puts -nonewline $fd $content
    close $fd
    file attributes $path -permissions $mode
    return $path
}
expect "ending .sh"          [attach::is_risky_file [risk_file a.sh "echo\n"]] 1
expect "script without ending" [attach::is_risky_file [risk_file skript "#!/bin/sh\n"]] 1
expect "script called .txt"  [attach::is_risky_file [risk_file b.txt "#!/bin/sh\n"]] 1
expect "program called .pdf" [attach::is_risky_file [risk_file c.pdf "\x7fELF\x02"]] 1
expect "execute permission"  [attach::is_risky_file [risk_file d.txt "text\n" 0700]] 1
expect "normal text"         [attach::is_risky_file [risk_file e.txt "text\n"]] 0
expect "empty file"          [attach::is_risky_file [risk_file f.txt ""]] 0

# A mail without attachments makes no folder
expect "no attachments" [forward::copy_attachments [mail ohne "From: j@example.org\nSubject: x\n${date}\nText\n"]] [list "" {} {}]

# Clean up and report
file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
