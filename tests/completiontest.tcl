#!/usr/bin/env tclsh
# KielMail - test of the text handling in lib/completion.tcl.
# Runs without a window and without any mail.
# Usage: tclsh tests/completiontest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
source -encoding utf-8 [file join $root lib completion.tcl]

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

expect "ein Teil" [completion::part "anna" 4] {0 4}
expect "zweiter Teil" [completion::part "a@x.de, ber" 11] {7 11}
expect "Cursor im ersten Teil" [completion::part "ann, b@x.de" 2] {0 3}
expect "Komma in Anführungszeichen trennt nicht" \
    [completion::part {"Müller, Eva" <e@x.de>, cl} 26] {23 26}
expect "Cursor im Namen mit Komma" [completion::part {"Müller, Eva" <e@x.de>} 10] {0 22}
expect "Semikolon trennt" [completion::part "a@x.de; ber" 11] {7 11}

expect "am Ende mit Komma für den nächsten" \
    [completion::replaced "ann" 0 3 "Anna <a@x.de>"] [list "Anna <a@x.de>, " 15]
expect "zweiter Empfänger" \
    [completion::replaced "a@x.de, ber" 7 11 "Bernd <b@x.de>"] [list "a@x.de, Bernd <b@x.de>, " 24]
expect "in der Mitte bleibt der Rest" \
    [completion::replaced "ann, c@x.de" 0 3 "Anna <a@x.de>"] [list "Anna <a@x.de>, c@x.de" 13]

puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
