#!/usr/bin/env tclsh
# KielMail - test of lib/editfind.tcl (find and replace in a text widget).
# Needs a display, because it uses a real Tk text widget (see CLAUDE.md:
# Xvfb :99 and DISPLAY=:99). Sends nothing and writes no files.
# Usage: tclsh tests/editfindtest.tcl

package require Tk
set root [file dirname [file dirname [file normalize [info script]]]]
foreach module {settings i18n editfind} {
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

# A text widget like the one of the compose window. The signature block
# is built as a string: the space in "-- " must stay.
set w .w
frame $w
text $w.text -undo 1
proc setup {body {signature ""}} {
    set t $::w.text
    $t delete 1.0 end
    $t edit reset
    $t insert 1.0 $body
    $t mark set sigstart end-1c
    $t mark gravity sigstart left
    $t mark set sigend end-1c
    $t mark gravity sigend right
    if {$signature ne ""} {
        $t insert end-1c "\n-- \n$signature"
    }
    $t mark gravity sigstart right
    $t mark gravity sigend left
    $t mark set insert 1.0
    $t edit reset
    set ::editfind::state($::w,needle) ""
    set ::editfind::state($::w,replacement) ""
    set ::editfind::state($::w,status) ""
}
proc content {} { return [$::w.text get 1.0 end-1c] }
proc marked {} {
    set r [$::w.text tag ranges found]
    return [expr {[llength $r] == 2 ? [$::w.text get {*}$r] : ""}]
}
proc needle {text {replacement ""}} {
    set ::editfind::state($::w,needle) $text
    set ::editfind::state($::w,replacement) $replacement
}
set t $w.text

# --- Finding: capitals, order, wrap, backward ---
setup "Eins zwei EINS drei eins"
needle eins
expect "first"  [list [editfind::next $w 1] [$t index {found.first}] [marked]] {1 1.0 Eins}
expect "second" [list [editfind::next $w 1] [$t index {found.first}] [marked]] {1 1.10 EINS}
expect "third"  [list [editfind::next $w 1] [$t index {found.first}]] {1 1.20}
expect "wraps"  [list [editfind::next $w 1] [$t index {found.first}]] {1 1.0}
expect "message after wrap" $editfind::state($w,status) "Oben fortgesetzt"
expect "backward wraps" [list [editfind::next $w -1] [$t index {found.first}]] {1 1.20}
expect "message" $editfind::state($w,status) "Unten fortgesetzt"
expect "backward" [list [editfind::next $w -1] [$t index {found.first}]] {1 1.10}
needle nichts
expect "not found" [editfind::next $w 1] 0
expect "its message" $editfind::state($w,status) "Nicht gefunden"
needle ""
expect "empty search" [editfind::next $w 1] 0

# --- The search text is literal ---
setup {a.c abc [x] $y -z \n}
foreach {text index} {a.c 1.0 {[x]} 1.8 {$y} 1.12 -z 1.15 {\n} 1.18} {
    $t mark set insert 1.0
    needle $text
    editfind::next $w 1
    expect "literal: $text" [$t index found.first] $index
}

# --- Replace step by step ---
setup "Hund Katze hund"
needle hund Vogel
editfind::replace $w
expect "first press only finds" [list [content] [marked]] {{Hund Katze hund} Hund}
editfind::replace $w
expect "replaced, next marked" [list [content] [marked]] {{Vogel Katze hund} hund}
editfind::replace $w
expect "second replaced" [content] "Vogel Katze Vogel"
$t edit undo
expect "Ctrl+Z: one replacement" [content] "Vogel Katze hund"

# A match that was edited meanwhile is not replaced
setup "Hund Katze"
needle Hund X
editfind::next $w 1
$t insert 1.2 "yy"
editfind::replace $w
expect "changed match stays" [string match "Huyynd*" [content]] 1

# A replacement containing the search text is not found again
setup "a a"
needle a aa
editfind::replace_all $w
expect "replacement with search text" [content] "aa aa"
expect "count" $editfind::state($w,status) "2 ersetzt"

# --- Replace all: one undo, signature untouched ---
setup "Kiel und KIEL" "Dieter\nKiel"
needle kiel Hamburg
editfind::replace_all $w
expect "signature untouched" [content] "Hamburg und Hamburg\n-- \nDieter\nKiel"
expect "marks around the signature" [$t get sigstart sigend] "\n-- \nDieter\nKiel"
expect "count without signature" $editfind::state($w,status) "2 ersetzt"
$t edit undo
expect "Ctrl+Z: all at once" [content] "Kiel und KIEL\n-- \nDieter\nKiel"
$t edit redo
expect "redo: all at once" [content] "Hamburg und Hamburg\n-- \nDieter\nKiel"

# Text below the signature (reply above the quote) is replaced
setup "oben Wort" "Sig Wort"
$t insert end-1c "\n\n> Wort"
needle Wort Neu
editfind::replace_all $w
expect "above and below the signature" [content] "oben Neu\n-- \nSig Wort\n\n> Neu"

# Without a signature everything is replaced
setup "x x"
needle x y
editfind::replace_all $w
expect "no signature" [content] "y y"

# Empty replacement deletes; nothing found changes nothing
setup "a-b-c"
needle - ""
editfind::replace_all $w
expect "delete" [content] "abc"
needle q z
editfind::replace_all $w
expect "nothing found" [list [content] $editfind::state($w,status)] {abc {Nicht gefunden}}

puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
