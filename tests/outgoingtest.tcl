#!/usr/bin/env tclsh
# KielMail - test of lib/outgoing.tcl: attachments with spaces at the end
# of lines must arrive unchanged, also if a server removes such spaces.
# Runs without a window, in a temporary home folder. Sends nothing.
# Usage: tclsh tests/outgoingtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set version test                 ;# for the line User-Agent
set home [file join [pwd] outgoingtest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads mailops attach outgoing reply send cardview} {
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

proc write_file {name bytes} {
    set fd [open $::home/$name wb]
    puts -nonewline $fd $bytes
    close $fd
    return $::home/$name
}

set id [accounts::create Test]
accounts::put $id address ich@example.org

# Files: name, content, expected encoding ("" = does not matter). Written
# as strings with \x20, so that no editor removes the spaces.
set files [list \
    ohne.txt    "Text\nzweite Zeile\n"                        7bit \
    leer.txt    "Zeile\x20\nmit Tab\t\nEnde\n"                quoted-printable \
    offen.txt   "Zeile\x20\x20\nohne Umbruch am Ende\x20"     quoted-printable \
    umbruch.txt "\x20\n\n\x20\n\n"                            quoted-printable \
    zeichen.txt "a=b =20\x20\n.\nFrom x\n#text/plain /etc/passwd\n--\x20\n" quoted-printable \
    umlaut.txt  [encoding convertto utf-8 "Grüße aus Kiel\x20\nund noch etwas mehr Text\n"] "" \
    binaer.bin  "\x00\x01\x20\n\xff"                          base64 \
    mail.eml    "From: a@example.org\nTo: b@example.org\nSubject: innen\nDate: Mon, 1 Jan 2024 10:00:00 +0100\n\nText\x20\n" 7bit]
set paths {}
foreach {name content encoding} $files {
    lappend paths [write_file $name $content]
}
set mail [outgoing::build [dict create id $id to du@example.org cc "" bcc "" \
    subject Test body "Hallo\n\n-- \nIch" attachments $paths]]
set mail [encoding convertto utf-8 $mail]

# The encodings in the order of the parts; the first one is the text
set encodings [lmap {- value} [regexp -all -inline -line {^Content-Transfer-Encoding: (.*)$} $mail] {set value}]
expect "Text der Mail" [lindex $encodings 0] quoted-printable
# The same mail after a server has removed the spaces at the ends of lines
regsub -all -line {[ \t]+$} $mail "" stripped
set sent [write_file gesendet $mail]
set damaged [write_file gekuerzt $stripped]
set n 0
foreach {name content encoding} $files {
    incr n
    if {$encoding ne ""} {
        expect "$name: Kodierung" [lindex $encodings $n] $encoding
    }
    # The part number from the list of attachments
    foreach entry [message::attachments $sent] {
        if {[dict get $entry name] eq $name} {
            set part [dict get $entry part]
        }
    }
    foreach {what file} [list "kommt unverändert an" $sent "auch ohne Leerzeichen am Zeilenende" $damaged] {
        # An attached mail must not be encoded, so it cannot be protected
        if {$name eq "mail.eml" && $file eq $damaged} {
            continue
        }
        attach::write_part $file $part $home/ergebnis
        set fd [open $home/ergebnis rb]
        expect "  $what" [read $fd] $content
        close $fd
    }
}
expect "eine Mail, $n Anhänge" [llength [message::attachments $sent]] $n

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
