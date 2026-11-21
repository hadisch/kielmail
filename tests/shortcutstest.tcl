#!/usr/bin/env tclsh
# KielMail - test of the overview of keyboard shortcuts.
# Runs without a window: every key of the table must be in the overview.
# Usage: tclsh tests/shortcutstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
foreach module {settings i18n keys shortcuts} {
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

# Every action of the table is in the overview, and the other way round
set in_table {}
foreach {action scope events shown} $keys::table {
    if {$action ni $in_table} {
        lappend in_table $action
    }
}
expect "alle Tasten in der Übersicht" [lsort $in_table] [lsort [shortcuts::actions]]
expect "keine Aktion doppelt" [llength [shortcuts::actions]] [llength [lsort -unique [shortcuts::actions]]]
foreach action [shortcuts::actions] {
    if {[llength [keys::texts $action]] == 0} {
        expect "Aktion $action hat eine Taste" 0 1
    }
}
# Every text of the overview is translated
foreach column $shortcuts::columns {
    foreach {title group} $column {
        foreach text [concat [list $title] [dict values $group]] {
            if {![::msgcat::mcexists $text]} {
                expect "Übersetzung für \"$text\"" 0 1
            }
        }
    }
}
expect "Strg und Einzeltaste" [keys::texts compose] {Strg+N m}
expect "Pfeiltaste" [keys::texts next_conv] {j ↓}
expect "Löschen" [keys::texts delete] {d Entf}

puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
