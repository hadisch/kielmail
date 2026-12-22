#!/usr/bin/env tclsh
# KielMail - test of lib/foldertree.tcl with special folder names.
# Needs a display (e.g. Xvfb). Uses a temporary home folder; sends
# nothing and does not talk to a server.
# Usage: tclsh tests/foldertreetest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] foldertreetest-home-[pid]]
file mkdir $home
set env(HOME) $home
package require Tk 8.6

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n theme keyring accounts syscheck toolconf folders foldertree folderpick folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
theme::init [file join $root images]
theme::apply light

# Replace the parts of the program that this test does not need
namespace eval quota   { proc image {id} { return "" } }
namespace eval tray    { proc mark_new {new} { incr ::counted } }
namespace eval search  { proc account {} { return $::id } }
namespace eval convlist {
    variable query ""
    variable folder ""
    proc end_search {} {}
}
proc tk_popup {menu x y} { set ::popup $menu }
proc folderpick::choose {args} { return $::choice }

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

# Run a command; returns its error message, "" if there is none
proc error_of {cmd} {
    if {[catch $cmd err]} {
        return $err
    }
    return ""
}

# One account; the names are typical for Exchange or hard for Tcl lists
set names [list INBOX "Gesendete Elemente" "Gelöschte Elemente" \
    "Projekte/Alte Sachen" "Klammer \{auf" "Quote \" \$x \[y\]" "Back\\slash" ~alt Projekte/~root]
set id [accounts::create Privat]
accounts::put $id address ich@example.org
foreach name $names {
    folderops::make_maildir [folders::path $id $name]
}
# "~" is the home folder of a user for Tcl 8.6: "~root" even exists
expect "alle Ordner gefunden" [folders::all $id] [lsort -dictionary $names]
expect "  liegen im Konto" [file isdirectory [accounts::maildir $id]/Projekte/~root/cur] 1
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# The widgets of the main window that foldertree.tcl uses
ttk::frame .left
ttk::treeview .left.tv -show tree -columns count -selectmode browse -height 20
text .mid
text .mid.t
pack .left.tv
pack .left
foldertree::fill
update
set tv .left.tv

foreach name $names {
    set row f:$id:$name

    # Rebuilding the tree (after every fetch) keeps the selection and
    # runs to its end, i.e. up to account_counts
    $tv selection set [list $row]
    set counted 0
    expect "Neu aufbauen: $name" [error_of foldertree::fill] ""
    expect "  Auswahl bleibt" [lindex [$tv selection] 0] $row
    expect "  Zähler aktualisiert" $counted 1

    # Right-click menu, at the place where the row is drawn
    $tv selection set [list account:$id]
    $tv see $row
    update
    lassign [$tv bbox $row] x y w h
    set popup ""
    expect "Rechtsklick: $name" [error_of [list foldertree::context_menu \
        $tv [expr {$x + 5}] [expr {$y + $h / 2}] 0 0]] ""
    expect "  Menü erscheint" $popup .left.menu
    expect "  Zeile ausgewählt" [lindex [$tv selection] 0] $row

    # Key c: change folder
    $tv selection set [list account:$id]
    set choice $name
    expect "Ordner wechseln: $name" [error_of foldertree::change_folder] ""
    expect "  Zeile ausgewählt" [lindex [$tv selection] 0] $row
}

# At start: the inbox
$tv selection set [list account:$id]
expect "Start" [error_of foldertree::select_start] ""
expect "  Posteingang ausgewählt" [lindex [$tv selection] 0] f:$id:INBOX

file delete -force $home
puts [expr {$failed == 0 ? "Alles in Ordnung." : "$failed Fehler."}]
exit [expr {$failed > 0}]
