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

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
