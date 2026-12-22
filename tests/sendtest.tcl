#!/usr/bin/env tclsh
# KielMail - test of lib/send.tcl: handing a mail to msmtp and what
# happens when msmtp fails. Runs without a window. Sends nothing: a small
# script takes the place of msmtp. Uses a temporary home folder and only
# addresses at example.org.
# Usage: tclsh tests/sendtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] sendtest-home-[pid]]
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
# The question when quitting is not shown here
proc winfo {what window} { return [expr {$window eq ".w" && $::window}] }
set window 1                   ;# 1 = the compose window .w is open
namespace eval action { proc quit {} { set ::quit 1 } }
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
proc send_mail {mail {encrypt 0} {fields {}}} {
    foreach name {stored closed message detail} {
        set ::$name ""
    }
    set ::done ""
    set ::ticks 0
    set ::busy 1
    set send::pending(.w) [list $::id $mail $fields $encrypt 1]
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

# --- The envelope sender is the address chosen in "From" ---
fake_msmtp "echo \"\$@\" > '$home/args'\ncat >/dev/null"
accounts::put $id aliases "info@example.net, Shop@Example.org"
foreach {what from expected} {
    "Hauptadresse"         ich@example.org   ich@example.org
    "Alias, andere Domain" info@example.net  info@example.net
    "Schreibweise"         shop@example.org  Shop@Example.org
    "fremde Adresse"       evil@example.com  ich@example.org
} {
    send_mail [mail 1000] 0 [list from $from]
    set args [string trim [read_bytes [file join $home args]]]
    expect "Umschlag-Absender: $what" [regexp -inline -- {--from=\S+} $args] --from=$expected
    expect "  über das Konto" [string match "* -a $id *" $args] 1
    file delete {*}[glob -directory $sent_dir *]
}

# --- Quitting while a mail is being sent ---
# Start sending without waiting for the end
proc begin {mail {encrypt 0}} {
    set ::message ""
    set ::done ""
    set ::quit 0
    set ::busy 1
    set send::pending(.w) [list $::id $mail {} $encrypt 1]
    set send::draft_of(.w) ""
    send::transmit .w $::id $mail
    after 300 {set ::go 1}
    vwait ::go
}
proc drafts {} { return [glob -nocomplain -directory $::drafts_dir *] }
proc copies {} { return [glob -nocomplain -directory $::sent_dir *] }
proc clean {} { file delete {*}[drafts] {*}[copies] }
proc alive {} {
    set pid [string trim [read_bytes [file join $::home pid]]]
    return [expr {![catch {exec kill -0 $pid 2>/dev/null}]}]
}
# Reads a little, then hangs. The second process keeps the pipe open, like
# a waiting secret-tool: cancelling must not wait for it.
fake_msmtp "echo \$\$ > '$home/pid'\nsleep 5 &\nhead -c 5000 >/dev/null\nsleep 5"
foreach {what window} {"" 1 ", Fenster schon geschlossen" 0} {
    set mail [mail 3000000]
    begin $mail
    expect "Abbrechen$what: wird gesendet" [list [send::active] [alive]] {.w 1}
    set start [clock milliseconds]
    expect "  abgebrochen" [send::cancel_all] 1
    expect "  sofort" [expr {[clock milliseconds] - $start < 1500}] 1
    expect "  msmtp beendet" [alive] 0
    expect "  Entwurf vollständig" [expr {[read_bytes [lindex [drafts] 0]] eq $mail}] 1
    expect "  nichts in Gesendet" [copies] {}
    expect "  nichts mehr aktiv" [send::active] {}
    if {$window} {
        expect "  Fenster wieder frei" $busy 0
    }
    clean
}
set window 1
begin [mail 200000] 1
expect "Abbrechen mit Verschlüsseln" [send::cancel_all] 1
expect "  kein Entwurf" [drafts] {}
# The drafts folder is missing: the user must see it, KielMail stays open
begin [mail 200000]
rename drafts::store_mail store_mail_real
proc drafts::store_mail {args} { error "Platte voll" }
expect "Entwurf nicht möglich: nicht beenden" [send::cancel_all] 0
expect "  Meldung" [string match "*Platte voll" $message] 1
rename drafts::store_mail {}
rename store_mail_real drafts::store_mail

# msmtp has just finished when the user cancels: the mail is out
fake_msmtp "cat > '$received'"
set mail [mail 1000]
set send::pending(.w) [list $id $mail {} 0 1]
set send::draft_of(.w) ""
send::transmit .w $id $mail
while {[chan pending output [lindex $send::process(.w) 0]] > 0 || [info exists mime::feeds([lindex $send::process(.w) 0],data)]} {
    update                     ;# hand over the mail, but do not see the end
    fileevent [lindex $send::process(.w) 0] readable {}
}
after 500                      ;# no event loop here
expect "schon verschickt: kein Abbruch" [send::cancel_all] 1
expect "  Kopie in Gesendet" [llength [copies]] 1
expect "  kein Entwurf" [drafts] {}
clean

# "Wait": quit after success, stay open after an error
proc wait_quit {} {
    set send::quit_waiting 1
    set guard [after 5000 {set ::done timeout}]
    while {$::done eq ""} {
        vwait ::done
    }
    after cancel $guard
    after 100 {set ::go 1}
    vwait ::go
    return $::quit
}
fake_msmtp "sleep 1\ncat > '$received'"
begin [mail 200000]
expect "Warten: beendet nach dem Versand" [wait_quit] 1
expect "  Kopie in Gesendet" [llength [copies]] 1
clean
fake_msmtp "sleep 1\nexit 69"
begin [mail 200000]
expect "Warten: Fehler, bleibt offen" [wait_quit] 0
expect "  Entwurf" [llength [drafts]] 1
clean

# --- Time limit: msmtp hangs, e.g. because the keyring is locked ---
set send::check_ms 100                   ;# 12 checks: 1.2 seconds
fake_msmtp "echo \$\$ > '$home/pid'\nsleep 20 &\nsleep 20"
foreach {what size encrypt drafts} {
    "kleine Mail"         1000    0 1
    "große Mail"          3000000 0 1
    "mit Verschlüsseln"   3000000 1 0
} {
    set mail [mail $size]
    set start [clock milliseconds]
    expect "Zeitgrenze, $what" [send_mail $mail $encrypt] failed
    expect "  bald nach der Grenze" [expr {[clock milliseconds] - $start < 4000}] 1
    expect "  Grund genannt" [string match "*Schlüsselbund gesperrt*" $detail] 1
    expect "  msmtp beendet" [alive] 0
    expect "  Fenster wieder frei" $busy 0
    expect "  Zahl der Entwürfe" [llength [drafts]] $drafts
    expect "  nichts mehr aktiv" [list [send::active] [array names send::watcher]] {{} {}}
    clean
}
# Slow, but it gets on: no time limit, although it takes much longer
set send::check_ms 50                    ;# 0.6 seconds without progress
fake_msmtp "for i in 1 2 3 4 5 6 7 8; do head -c 100000 >/dev/null; sleep 0.3; done\ncat > /dev/null"
expect "langsamer Versand läuft weiter" [send_mail [mail 1000000]] sent
expect "  länger als die Grenze" [expr {$ticks > 100}] 1
expect "  keine Prüfung bleibt übrig" [array names send::watcher] {}
clean
set send::check_ms 10000

# Cancelled while gpg still signs: its late result must not send the mail
set ::sent_anyway 0
rename send::transmit transmit_real
proc send::transmit {args} { set ::sent_anyway 1 }
set send::pending(.w) [list $id [mail 1000] {} 0 7]
expect "Abbrechen beim Signieren" [send::cancel_all] 1
send::signed .w 7 $id {} {} {ok 1 signature x micalg pgp-sha256}
send::encrypted .w 7 $id {} {ok 1 data x}
# The same window sends again: the result of the first try does not count
set send::pending(.w) [list $id [mail 1000] {} 0 8]
send::signed .w 7 $id {} {} {ok 1 signature x micalg pgp-sha256}
expect "  spätes Ergebnis wird nicht gesendet" $sent_anyway 0
send::forget .w
clean

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
