#!/usr/bin/env tclsh
# KielMail - test of quitting while a fetch runs: actions that wait for its
# end must not get lost (DESIGN.md, section 17). Runs the whole program in
# a second process. Needs a display (e.g. Xvfb). Uses a temporary home
# folder and stand-ins for the tools; mbsync never comes to an end.
# Usage: tclsh tests/quittest.tcl

set test_root [file dirname [file dirname [file normalize [info script]]]]

# --- The second process: do something during the fetch, then quit ---
if {[lindex $argv 0] eq "child"} {
    set what [lindex $argv 1]
    set argv {}
    proc bgerror {text} { puts "Hintergrundfehler: $text" }
    source $test_root/kielmail.tcl
    after 1000 {set ::go 1}
    vwait ::go
    puts "Abruf läuft: [fetch::busy privat]"
    if {$what eq "entwurf"} {
        drafts::remove [list privat Drafts eins]
        drafts::remove [list privat Drafts zwei]
    } else {
        convlist::select 0
        convops::delete
    }
    action::quit
    puts "nicht beendet"
    exit 1
}

set home [file join [pwd] quittest-home-[pid]]
file mkdir $home/bin $home/.config/kielmail
set env(HOME) $home
set env(XDG_RUNTIME_DIR) $home   ;# not the pipe of a KielMail that is running
set env(PATH) "$home/bin:$env(PATH)"
foreach {tool script} [list msmtp "exit 0" secret-tool "exit 0" curl "exit 0" vdirsyncer "exit 0" \
        mbsync "echo \$\$ >$home/mbsync.pid\nexec sleep 60"] {
    set fd [open $home/bin/$tool w]
    puts $fd "#!/bin/sh\n$script"
    close $fd
    file attributes $home/bin/$tool -permissions 0755
}

set test_failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what:\n  bekommen: \"$result\"\n  erwartet: \"$expected\""
        incr ::test_failed
    }
}

set fd [open $home/.config/kielmail/kielmail.conf w]
puts $fd "\[general\]\nlanguage = de\nreported_missing = tktray khard w3m gpg\n"
puts $fd "\[account privat\]\nname = Privat\naddress = ich@example.org\nfetch_minutes = 5"
puts $fd "imap_server = imap.example.org\nimap_user = ich\nsmtp_server = smtp.example.org\nsmtp_user = ich"
close $fd
set top $home/.local/share/kielmail/mail/privat
foreach folder {INBOX Drafts Trash} {
    foreach sub {cur new tmp} { file mkdir $top/$folder/$sub }
}
proc mail {folder name} {
    set fd [open $::top/$folder/cur/$name w]
    puts $fd "From: a@example.org\nTo: ich@example.org\nSubject: $name\nMessage-ID: <$name@example.org>\nDate: Mon, 2 Nov 2026 10:00:00 +0100\n\nText"
    close $fd
}
proc names {folder} {
    return [lsort [lmap f [glob -nocomplain $::top/$folder/{cur,new}/*] {file tail $f}]]
}
mail Drafts eins:2,DS
mail Drafts zwei,U=3:2,DS
mail Drafts drei:2,DS
mail INBOX brief:2,S

foreach {what answer} {entwurf "verworfene Entwürfe" mail "gelöschte Mail"} {
    set start [clock milliseconds]
    set code [catch {exec [info nameofexecutable] [info script] child $what 2>@1} output]
    expect "$answer: sauber beendet" [list $code $output] {0 {Abruf läuft: 1}}
    expect "  ohne auf den Abruf zu warten" [expr {[clock milliseconds] - $start < 15000}] 1
    # The stand-in for mbsync must be gone, not only forgotten
    set fd [open $home/mbsync.pid]
    set process [string trim [read $fd]]
    close $fd
    expect "  mbsync ist beendet" [file exists /proc/$process] 0
    catch {exec kill $process}
}
expect "Entwürfe gelöscht, der andere bleibt" [names Drafts] drei:2,DS
expect "Mail im Papierkorb" [list [names INBOX] [names Trash]] {{} brief:2,S}

file delete -force $home
puts [expr {$test_failed ? "$test_failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$test_failed ? 1 : 0}]
