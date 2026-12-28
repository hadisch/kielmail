#!/usr/bin/env tclsh
# KielMail - test of lib/autostart.tcl: an autostart switched off by the
# desktop stays off. Needs no window; uses a temporary home folder.
# Usage: tclsh tests/autostarttest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] autostarttest-home-[pid]]
file mkdir $home
set env(HOME) $home
set env(XDG_CONFIG_HOME) $home/config
source -encoding utf-8 [file join $root lib i18n.tcl]
source -encoding utf-8 [file join $root lib autostart.tcl]
i18n::init [file join $root msgs] de
namespace eval tray { proc problem {} { return "" } }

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
proc change {from to} {
    set text [string map [list $from $to] [autostart::read_file]]
    set fd [open [autostart::file_path] w]
    puts -nonewline $fd $text
    close $fd
}

expect "am Anfang aus" [autostart::enabled] 0
expect "eingeschaltet" [list [autostart::set_enabled 1] [autostart::enabled]] {{} 1}
# The repository was moved: the command is corrected at the next start
change "Exec=" "Exec=/alt"
autostart::repair
expect "Befehl berichtigt" [string match "*[autostart::exec_line]\n*" [autostart::read_file]] 1

# XFCE writes "Hidden", GNOME "X-GNOME-Autostart-enabled" (KN12)
foreach {line on} {
    Hidden=true                          0
    X-GNOME-Autostart-enabled=false      0
    "X-GNOME-Autostart-enabled = False"  0
    X-GNOME-Autostart-enabled=true       1
    Hidden=false                         1
} {
    autostart::set_enabled 1
    change "Terminal=false" "Terminal=false\n$line"
    expect "$line" [autostart::enabled] $on
    if {!$on} {
        change "Exec=" "Exec=/alt"
        set before [autostart::read_file]
        autostart::repair
        expect "  bleibt aus" [autostart::read_file] $before
    }
}
expect "ausgeschaltet" [list [autostart::set_enabled 0] [file exists [autostart::file_path]]] {{} 0}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
