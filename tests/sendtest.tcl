#!/usr/bin/env tclsh
# KielMail - test of lib/send.tcl: handing a mail to msmtp and what
# happens when msmtp fails. Runs without a window. Sends nothing: a small
# script takes the place of msmtp. Uses a temporary home folder and only
# addresses at example.org.
# Usage: tclsh tests/sendtest.tcl

set script [file normalize [info script]]
set root [file dirname [file dirname $script]]

# "sendtest.tcl quit <home>" is started by the test itself, see below
set quit_run [expr {[lindex $argv 0] eq "quit"}]
set home [expr {$quit_run ? [lindex $argv 1] : [file join [pwd] sendtest-home-[pid]]}]
file mkdir [file join $home bin]
set env(HOME) $home
set env(PATH) "[file join $home bin]:$env(PATH)"

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message mailops threads gpg cardview attach outgoing reply drafts send folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de

# Replace the parts of the program that need the window or the network
namespace eval fetch { proc busy {id} { return 0 } }
namespace eval mainwindow { proc status {args} {} }
namespace eval contacts { proc remember {args} {} }
namespace eval foldertree { proc fill {} {} }
namespace eval convlist {
    variable id ""
    variable folder ""
}
namespace eval compose {
    proc draft_stored {w reference fields} { set ::stored $reference }
    proc discard {w} { set ::closed 1 }
}
proc winfo {args} { return 1 }
proc mailops::sync_soon {id} { set ::done sent }
proc drafts::refresh {args} {}
proc send::busy {w on} { set ::busy $on }
proc tk_messageBox {args} {
    set ::message [dict get $args -message]
    set ::detail [expr {[dict exists $args -detail] ? [dict get $args -detail] : ""}]
    set ::done failed
}

# An error in the event loop would otherwise only be a line of text
proc bgerror {text} {
    set ::done "Fehler: $text"
}

set failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what:\n  bekommen: \"[string range $result 0 200]\"\n  erwartet: \"[string range $expected 0 200]\""
        incr ::failed
    }
}

# Content of a file, "" if there is none
proc read_bytes {file} {
    if {![file exists $file]} {
        return ""
    }
    set fd [open $file rb]
    set bytes [read $fd]
    close $fd
    return $bytes
}

# The stand-in for msmtp: a shell script with these lines
proc fake_msmtp {lines} {
    set file [file join $::home bin msmtp]
    set fd [open $file w]
    puts $fd "#!/bin/sh\n$lines"
    close $fd
    file attributes $file -permissions 0755
}

# A mail with an attachment of this size
proc mail {size} {
    return "From: ich@example.org\nTo: du@example.org\nSubject: Test\n\n[string repeat "Zeile mit Text und Leerzeichen \n" [expr {$size / 32}]]Ende\n"
}

# Send a mail and wait for the end. A timer counts meanwhile: 0 would
# mean that the window was frozen.
proc tick {} {
    incr ::ticks
    set ::timer [after 10 tick]
}
proc send_mail {mail {encrypt 0}} {
    foreach name {stored closed message detail} {
        set ::$name ""
    }
    set ::done ""
    set ::ticks 0
    set ::busy 1
    set send::pending(.w) [list $::id $mail {} $encrypt]
    set send::draft_of(.w) ""
    tick
    set guard [after 30000 {set ::done timeout}]
    if {[catch {send::transmit .w $::id $mail} err]} {
        set ::done "Fehler: $err"
    }
    while {$::done eq ""} {
        vwait ::done
    }
    after cancel $guard
    after cancel $::timer
    return $::done
}

# --- Quitting while msmtp still reads (second process, see the end) ---
if {$quit_run} {
    send::transmit .w test [mail 3000000]
    # A moment later the user quits: msmtp has only a part of the mail
    after 100 {set ::go 1}
    vwait ::go
    send::finish_all
    exit 0
}

set id [accounts::create Test]
accounts::put $id address ich@example.org
foreach folder {INBOX Drafts Sent} {
    folderops::make_maildir [folders::path $id $folder]
}
set drafts_dir [file join [folders::path $id Drafts] cur]
set sent_dir [file join [folders::path $id Sent] cur]

# --- msmtp fails early, without reading the mail (no network, login) ---
fake_msmtp "head -c 50 >/dev/null\necho 'msmtp: cannot connect'\nexit 69"
foreach size {1000 200000 5000000} {
    set mail [mail $size]
    expect "Fehler bei $size Bytes gemeldet" [send_mail $mail] failed
    expect "  Meldung" $message "Senden fehlgeschlagen. Die Mail liegt in den Entwürfen."
    expect "  Text von msmtp" $detail "msmtp: cannot connect"
    expect "  Fenster wieder frei" $busy 0
    set files [glob -nocomplain -directory $drafts_dir *]
    expect "  ein Entwurf" [llength $files] 1
    expect "  Entwurf vollständig" [expr {[read_bytes [lindex $files 0]] eq $mail}] 1
    expect "  nichts in Gesendet" [glob -nocomplain -directory $sent_dir *] {}
    file delete {*}$files
}
# It ends without reading anything at all
fake_msmtp "echo 'msmtp: account not found'\nexit 78"
expect "Fehler ohne zu lesen" [send_mail [mail 200000]] failed
expect "  Text von msmtp" $detail "msmtp: account not found"
file delete {*}[glob -directory $drafts_dir *]
# To be encrypted: no draft
expect "Fehler bei Verschlüsseln" [send_mail [mail 200000] 1] failed
expect "  kein Entwurf" [glob -nocomplain -directory $drafts_dir *] {}

# --- Success: msmtp gets every byte, the window stays usable ---
set received [file join $home received]
fake_msmtp "sleep 1\ncat > '$received'"
foreach size {1000 3000000} {
    set mail [mail $size]
    expect "Versand mit $size Bytes" [send_mail $mail] sent
    expect "  vollständig bei msmtp" [expr {[read_bytes $received] eq $mail}] 1
    expect "  Fenster bleibt bedienbar" [expr {$ticks > 20}] 1
    set files [glob -nocomplain -directory $sent_dir *]
    expect "  Kopie in Gesendet" [expr {[read_bytes [lindex $files 0]] eq $mail}] 1
    expect "  kein Entwurf" [glob -nocomplain -directory $drafts_dir *] {}
    file delete {*}$files
}

# --- Quitting KielMail while msmtp still reads: the mail must arrive
# complete. Otherwise msmtp would take the early end for the end of the
# mail and send only a part of it.
file delete $received
fake_msmtp "sleep 1\ncat > '$received.part'\nmv '$received.part' '$received'"
if {[catch {exec [info nameofexecutable] $script quit $home} err]} {
    puts $err
}
for {set i 0} {$i < 100 && ![file exists $received]} {incr i} {
    after 100
}
expect "Beenden beim Senden: Mail vollständig" \
    [expr {[file exists $received] && [read_bytes $received] eq [mail 3000000]}] 1

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
