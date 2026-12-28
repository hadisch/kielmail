#!/usr/bin/env tclsh
# KielMail - test of the files that KielMail writes: nothing gets lost on a
# full disk, nobody else can read them, user names of the form DOMAIN\name.
# Runs without a window, uses a temporary home folder.
# Usage: tclsh tests/configfiletest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] configfiletest-home-[pid]]
file mkdir $home
set env(HOME) $home
foreach module {settings i18n syscheck keyring accounts toolconf} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
# Called again as a child process: only try to write (see "full disk")
if {[lindex $argv 0] eq "write"} {
    set env(HOME) [lindex $argv 1]
    foreach dir {signature_dir headers_dir} {
        set accounts::$dir [string map [list $home $env(HOME)] [set accounts::$dir]]
    }
    file delete -force $home
    exit [catch {accounts::set_[lindex $argv 2] privat [string repeat neu 5000]}]
}
i18n::init [file join $root msgs] de
syscheck::run

set version test                         ;# kielmail.tcl sets it, settings::save writes it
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

# --- Full disk (KN9) ---
# "ulimit -f 0" lets every write fail, like a full disk. The signal that
# comes with it is ignored, so the program sees a normal error.
accounts::set_signature privat "Alte Signatur"
accounts::set_headers privat "X-Alt: ja"
foreach {what command get old} {
    Signatur   signature accounts::signature "Alte Signatur"
    Kopfzeilen headers   accounts::headers   "X-Alt: ja"
} {
    set status [catch {exec sh -c "trap '' XFSZ; ulimit -f 0; exec \"\$@\"" - \
        [info nameofexecutable] [info script] write $home $command}]
    expect "$what bei voller Platte: Fehler" $status 1
    expect "  alte Fassung noch da" [$get privat] $old
}

# --- Only the user may read them (KN10) ---
file mkdir [file dirname $settings::file]
close [open $settings::file w 0644]      ;# from an older version
settings::load
settings::put general mode dark
settings::save
settings::save
accounts::set_signature privat "Gruß"
expect "Rechte der Einstellungen" [file attributes $settings::file -permissions] 00600
expect "  der Sicherung" [file attributes $settings::file.bak -permissions] 00600
expect "  der Signatur" [file attributes [accounts::signature_file privat] -permissions] 00600

# --- User names like FIRMA\dieter (KN11) ---
foreach {user valid} [list \
    {FIRMA\dieter} 1  dieter 1  ich@example.org 1  müller 1 \
    "" 0  "a b" 0  "a\"b" 0  "a\\" 0  "\\a" 0  {a\b\c} 0 \
] {
    expect "Benutzer \"$user\" gültig" [accounts::valid_user $user] $valid
}
set id [accounts::create Firma]
foreach {key value} {
    address ich@example.org imap_server localhost imap_user {FIRMA\dieter}
    smtp_server localhost smtp_user {FIRMA\dieter}
} {
    accounts::put $id $key $value
}
settings::save
settings::load
expect "nach dem Laden" [accounts::get $id imap_user] {FIRMA\dieter}
expect "keine Beanstandung" [accounts::check $id] {}
# msmtp takes the text between the quotes as it is
expect "msmtprc" [regexp -line {^user "FIRMA\\dieter"$} [toolconf::msmtp_account $id]] 1
# mbsync has to log in with exactly this name: ask it, with a small server
# on this computer (without encryption, only in this test)
proc client {channel host port} {
    fconfigure $channel -buffering line -translation crlf -blocking 0
    puts $channel "* OK \[CAPABILITY IMAP4rev1\] test"
    fileevent $channel readable [list command $channel]
}
proc command {channel} {
    if {[gets $channel line] < 0} {
        if {[eof $channel]} { close $channel }
        return
    }
    if {[regexp {^\S+ LOGIN (.*)$} $line -> ::login]} {
        puts $channel "[lindex [split $line] 0] NO that is enough"
    }
}
set server [socket -server client -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $server -sockname] 2]
regexp -line {^User .*$} [toolconf::mbsync_account $id] user_line
set fd [open $home/mbsyncrc w]
puts $fd "IMAPAccount a\nHost 127.0.0.1\nPort $port\n$user_line\nPass x\nTLSType None\nAuthMechs LOGIN\n
IMAPStore a-far\nAccount a\n\nMaildirStore a-near\nPath $home/m/\nInbox $home/m/INBOX\n
Channel a\nFar :a-far:\nNear :a-near:\n"
close $fd
file mkdir $home/m
set login ""
set fd [open "|mbsync -c $home/mbsyncrc --list a </dev/null 2>@1" r]
fconfigure $fd -blocking 0
fileevent $fd readable {append output [read $fd]; if {[eof $fd]} {fileevent $fd readable {}; set done 1}}
after 10000 {set done 0}
vwait done
expect "Anmeldung von mbsync" $login {"FIRMA\\dieter" "x"}
catch {close $fd}
close $server

# --- A wrong language in the settings file (KN14) ---
foreach language {de/x ../de "de de" xx {[exit]}} {
    expect "Sprache \"$language\": kein Fehler" [catch {i18n::init [file join $root msgs] $language} err] 0
    expect "  Texte sind da" [expr {[mc "Cancel"] in {Cancel Abbrechen}}] 1
}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
