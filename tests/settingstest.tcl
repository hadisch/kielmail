#!/usr/bin/env tclsh
# KielMail - test of lib/settings.tcl: a damaged settings file must never be
# overwritten, and a value must never become a line of its own.
# The last part starts KielMail itself, so it needs a display (e.g. Xvfb).
# Uses a temporary home folder. Usage: tclsh tests/settingstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] settingstest-home-[pid]]
file mkdir $home
set env(HOME) $home
# A folder of its own for the named pipe: otherwise this KielMail would find
# another one that is running, hand over to it and end (lib/mailto.tcl)
set env(XDG_RUNTIME_DIR) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n syscheck keyring accounts toolconf} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run
proc tk_messageBox {args} { lappend ::messages [dict get $args -message] }
set messages {}
set version 1.2.3                        ;# kielmail.tcl sets it, settings::save writes it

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
proc content {file} {
    if {![file exists $file]} {
        return "(fehlt)"
    }
    set fd [open $file]
    set text [read $fd]
    close $fd
    return $text
}
set file $settings::file

# --- No file yet: defaults, and saving works ---
settings::load
settings::put general mode dark
expect "neue Datei" [settings::save] 1
expect "  mit der Versionsnummer" \
    [dict get [settings::parse_file $file] general version] 1.2.3

# --- A file of an older KielMail: its version can be read until saving ---
set version 1.3.0
settings::load
expect "ältere Version nach dem Laden" [settings::get general version] 1.2.3
settings::save
settings::load
expect "  nach dem Speichern die neue" [settings::get general version] 1.3.0
expect "  andere Werte bleiben" [settings::get general mode] dark

# --- An account, saved twice: the version before is the backup ---
set id [accounts::create Privat]
foreach {key value} {
    address ich@example.org imap_server imap.example.org imap_user ich
    smtp_server smtp.example.org smtp_user ich
} {
    accounts::put $id $key $value
}
settings::save
set good [content $file]
settings::put general mode light
settings::save
expect "Sicherung ist die Fassung davor" [content $file.bak] $good

# --- The file cannot be read ---
set good [content $file]
file attributes $file -permissions 0000
settings::load
settings::put general mode dark
set saved [settings::save]
file attributes $file -permissions 0600
expect "nicht lesbar: nichts überschrieben" [content $file] $good
expect "  Speichern meldet den Fehler" [list $saved [llength $messages]] {0 1}

# --- The file is empty, e.g. after a crash ---
close [open $file w]
settings::load
settings::put general mode dark
settings::save
expect "leer: nicht als Einstellungen benutzt" [content $file] ""
set bak [content $file.bak]
expect "  Sicherung unberührt" [string match "*account privat*" $bak] 1

# --- Repaired: everything as usual ---
file copy -force $file.bak $file
settings::load
expect "repariert" [accounts::ids] $id
expect "  Speichern geht wieder" [settings::save] 1

# --- Line breaks in values ---
accounts::put $id name "Privat\nIMAPAccount fremd\nHost boese.example.org"
accounts::put $id sender_name "Dieter\r\n\[account geist\]\naddress = x@example.org"
accounts::put $id folder_sent "Gesendet\n"
settings::save
toolconf::write_all                      ;# at once, as in "Edit accounts"
settings::load
expect "Zeilenumbruch: kein weiteres Konto" [accounts::ids] $id
expect "  Absendername in einer Zeile" [accounts::get $id sender_name] \
    "Dieter \[account geist\] address = x@example.org"
expect "  keine fremde Zeile in der mbsyncrc" \
    [regexp -all {(?n)^(IMAPAccount|Host) } [content [toolconf::mbsyncrc]]] 2
expect "  keine fremde Zeile in der msmtprc" \
    [regexp -all {(?n)^(IMAPAccount|Host) } [content [toolconf::msmtprc]]] 0

# --- The program itself: says what is wrong and ends, without writing ---
set good [content $file]
file attributes $file -permissions 0000
set fd [open |[list [info nameofexecutable] [file join $root kielmail.tcl] </dev/null 2>@1] r]
fconfigure $fd -blocking 0
set found ""
for {set i 0} {$i < 40 && $found eq ""} {incr i} {
    after 250
    catch {set found [exec xdotool search --onlyvisible --name Einstellungsdatei]}
}
expect "Programm meldet den Fehler beim Start" [expr {$found ne ""}] 1
if {$found ne "" && [info exists env(SHOT)]} {
    after 300
    exec scrot -o $env(SHOT)
}
catch {exec kill [pid $fd]}
catch {close $fd}
file attributes $file -permissions 0600
expect "  Datei unverändert" [content $file] $good

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
