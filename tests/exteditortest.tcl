#!/usr/bin/env tclsh
# KielMail - test of lib/exteditor.tcl (command and terminal).
# Runs without a window. Uses a temporary folder with empty test programs
# as the only PATH. Nothing is started.
# Usage: tclsh tests/exteditortest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

set home [file join [pwd] exteditortest-home-[pid]]
set bin [file join $home bin]
file mkdir $bin
set env(HOME) $home
set env(PATH) $bin
unset -nocomplain env(TERMINAL)

foreach module {settings i18n outgoing exteditor} {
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

# An empty program in the test PATH
proc program {name} {
    set path [file join $::bin $name]
    close [open $path w]
    file attributes $path -permissions 0755
    return $path
}

# --- Not configured ---
expect "no command: not configured" [exteditor::configured] 0
settings::put general external_editor "   "
expect "only spaces: not configured" [exteditor::configured] 0
settings::put general external_editor micro
expect "command: configured" [exteditor::configured] 1

# --- Splitting into words: nothing is evaluated ---
expect "one word"    [exteditor::words micro] micro
expect "options"     [exteditor::words "code --wait"] {code --wait}
expect "quoted path" [exteditor::words {"/opt/mein editor/ed" -x}] {{/opt/mein editor/ed} -x}
expect "line break"  [exteditor::words "code\n--wait"] {code --wait}
expect "empty"       [exteditor::words "  "] ""
expect "missing quote" [exteditor::words {"micro}] ""
expect "brackets stay text" [exteditor::words {[exit] $HOME}] {{[exit]} {$HOME}}
expect "no shell"    [exteditor::words {micro;rm x}] [list "micro;rm" x]

# Words that Tcl's "open |" would read as pipes or redirections
foreach bad {{micro | rm} {micro > x} {micro < x} {micro 2> x} {micro &} {micro >& x}} {
    expect "not allowed: $bad" [exteditor::words $bad] ""
}
expect "options with = stay" [exteditor::words {ed --a=b -2}] {ed --a=b -2}

# --- Text from the editor ---
set old "Text\n\n-- \nDieter"
expect "line break at the end" [exteditor::clean_text $old "Neu\n\n-- \nDieter\n"] "Neu\n\n-- \nDieter"
expect "space in -- put back" [exteditor::clean_text $old "Neu\n\n--\nDieter\n"] "Neu\n\n-- \nDieter"
expect "without signature before" [exteditor::clean_text "Text" "a\n--\nb\n"] "a\n--\nb"

# --- The whole call ---
program micro
program xfce4-terminal
settings::put general external_editor "micro --flag"
settings::put general external_terminal 1
expect "in a terminal" [exteditor::call "/tmp/a b.txt"] \
    {xfce4-terminal --disable-server -x micro --flag {/tmp/a b.txt}}
settings::put general external_terminal 0
expect "without a terminal" [exteditor::call /tmp/a.txt] {micro --flag /tmp/a.txt}
file delete [file join $bin micro] [file join $bin xfce4-terminal]

# --- Check of the dialog ---
expect "empty is fine" [exteditor::problem "" 1] ""
expect "unreadable" [exteditor::problem {"micro} 0] \
    "Der Befehl ist nicht lesbar. Bitte die Anführungszeichen prüfen."
expect "not found" [exteditor::problem micro 0] "Das Programm „micro“ wurde nicht gefunden."
expect "shell text is no program" [exteditor::problem {true;micro} 0] \
    "Das Programm „true;micro“ wurde nicht gefunden."
program micro
expect "installed meanwhile" [exteditor::problem micro 0] ""
expect "no terminal" [exteditor::problem micro 1] \
    "Es wurde kein Terminalprogramm gefunden. Bitte eines installieren oder die Variable TERMINAL setzen."

# --- Terminals: waiting options, order ---
expect "none" [exteditor::terminal] ""
program xterm
expect "xterm"   [exteditor::terminal] {xterm -e}
expect "terminal found" [exteditor::problem micro 1] ""
program gnome-terminal
expect "gnome waits" [exteditor::terminal] {gnome-terminal --wait --}
program xfce4-terminal
expect "xfce waits"  [exteditor::terminal] {xfce4-terminal --disable-server -x}
program konsole
expect "konsole waits" [exteditor::terminal] {konsole --nofork -e}
program foot
expect "foot first"  [exteditor::terminal] {foot}

# --- $TERMINAL comes first ---
set env(TERMINAL) konsole
expect "known: its options" [exteditor::terminal] {konsole --nofork -e}
program meinterm
set env(TERMINAL) meinterm
expect "unknown: -e" [exteditor::terminal] {meinterm -e}
set env(TERMINAL) "meinterm --hell"
expect "own options"  [exteditor::terminal] {meinterm --hell -e}
set env(TERMINAL) gibtsnicht
expect "missing: the list" [exteditor::terminal] {foot}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
