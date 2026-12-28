#!/usr/bin/env tclsh
# KielMail - test: folder names are text, never patterns. Characters like
# [ ] * ? in a name (e.g. "[Gmail]/Archiv") must not match other folders.
# Needs a display (e.g. Xvfb). Uses a temporary home folder; sends
# nothing and does not talk to a server.
# Usage: tclsh tests/folderpatterntest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] folderpatterntest-home-[pid]]
file mkdir $home
set env(HOME) $home
package require Tk 8.6

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n theme keyring accounts syscheck toolconf folders foldertree threads mailops folderpick convops reply folderops} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
theme::init [file join $root images]
theme::apply light

# Replace the parts of the program that this test does not need
namespace eval quota  { proc image {id} { return "" } }
namespace eval tray   { proc mark_new {new} {} }
namespace eval search { proc starts_with {text prefix} {
    return [string equal -length [string length $prefix] $text $prefix]
} }
namespace eval fetch {
    proc busy {id} { return 0 }
    proc add {id} {}
    proc then {id cmd} {}
}
namespace eval convlist {
    variable id ""
    variable folder ""
    variable query ""
    variable selected -1
    proc show {args} {}
    proc reload_next {args} {}
    proc reload_select {args} {}
}
namespace eval mainwindow { proc status {text args} { set ::status $text } }
proc tk_popup {menu x y} {}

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

# Write one unread mail into a folder; returns its path
proc put_mail {id folder number} {
    set file [file join [folders::path $id $folder] cur 170000000$number.1.host,U=$number:2,]
    set fd [open $file w]
    puts $fd "From: a@example.org\nSubject: $number\nDate: Thu, 17 Dec 2026 10:00:00 +0100\nMessage-ID: <$number@example.org>\n\nHallo"
    close $fd
    return $file
}

set id [accounts::create Test]
accounts::put $id address ich@example.org
accounts::put $id folder_archive {[Gmail]/Archiv}
foreach name {INBOX {[Gmail]/Archiv} {[Gmail]/Archiv/2026} {[Gmail]/Archiv/Alt}
        {Projekte [alt]} {Projekte [alt]/2020} {Stern*} Sternwarte/Kiel} {
    folderops::make_maildir [folders::path $id $name]
}
syscheck::run                  ;# which tools are installed
toolconf::write_mblaze         ;# settings of mblaze, as in the program

# The widgets of the main window that foldertree.tcl uses
ttk::frame .left
ttk::treeview .left.tv -show tree -columns count -height 20
pack .left.tv
pack .left

# --- Subfolders: rename and delete are only offered without them
expect "Unterordner bei \[ \]" [folderops::has_children $id {Projekte [alt]}] 1
expect "Unterordner bei \[Gmail\]" [folderops::has_children $id {[Gmail]/Archiv}] 1
expect "kein Unterordner: 2020" [folderops::has_children $id {Projekte [alt]/2020}] 0
expect "Stern* trifft nicht Sternwarte/Kiel" [folderops::has_children $id Stern*] 0

# The worst case: the last step of deleting a folder must not remove the
# mails of a subfolder
set file [put_mail $id {Projekte [alt]/2020} 1]
folderops::remove_step3 $id {Projekte [alt]} 1
expect "Löschen lässt Mails im Unterordner" [file exists $file] 1
if {![file exists $file]} {
    folderops::make_maildir [folders::path $id {Projekte [alt]}]
    folderops::make_maildir [folders::path $id {Projekte [alt]/2020}]
}

# The right-click menu offers neither of them
foldertree::fill
foreach {name state} {{Projekte [alt]} disabled {Projekte [alt]/2020} normal} {
    set row [list f:$id:$name]
    .left.tv see [lindex $row 0]
    update
    lassign [.left.tv bbox [lindex $row 0]] x y w h
    foldertree::context_menu .left.tv [expr {$x + 5}] [expr {$y + $h / 2}] 0 0
    expect "Menü $name: Umbenennen" [.left.menu entrycget 1 -state] $state
    expect "Menü $name: Löschen" [.left.menu entrycget 2 -state] $state
}

# --- Archive below [Gmail]
put_mail $id {[Gmail]/Archiv/2026} 2
put_mail $id {[Gmail]/Archiv/Alt} 3
put_mail $id Sternwarte/Kiel 4
foldertree::fill
set tv .left.tv
expect "Jahr unter dem Archiv" [$tv parent "f:$id:\[Gmail\]/Archiv/2026"] "f:$id:\[Gmail\]/Archiv"
expect "Ordner im Archiv: Symbol" [$tv item "f:$id:\[Gmail\]/Archiv/Alt" -image] img::year
expect "Jahr ohne Zähler" [$tv set "f:$id:\[Gmail\]/Archiv/2026" count] ""
expect "Ordner im Archiv ohne Zähler" [$tv set "f:$id:\[Gmail\]/Archiv/Alt" count] ""
expect "eigener Ordner mit Zähler" [$tv set f:$id:Sternwarte/Kiel count] 1
expect "Name in der Ordnerauswahl" \
    [folderpick::folder_label {[Gmail]/Archiv/2026} [folders::standard $id]] "Archiv/2026"

# Key a in a year folder: the mail stays, with its number ",U="
set file [put_mail $id {[Gmail]/Archiv/2026} 5]
set status ""
convops::run archive $id {[Gmail]/Archiv/2026} [list [list $file]] 1 0 0
expect "schon im Archiv: Datei unverändert" [file exists $file] 1
expect "schon im Archiv: Meldung" $status "Die Unterhaltung ist schon im Archiv."
# The same for a single mail (menu "More" on a card)
foreach folder {{[Gmail]/Archiv/2026} {[Gmail]/Archiv}} {
    set file [put_mail $id $folder 7]
    set status ""
    convops::mail_now archive $id $file ""
    expect "einzelne Mail schon in $folder: unverändert" [file exists $file] 1
    expect "  Meldung" $status "Diese Mail ist schon im Archiv."
}
set file [put_mail $id INBOX 8]
convops::mail_now archive $id $file ""
expect "einzelne Mail aus dem Posteingang" \
    [llength [glob -nocomplain -directory [folders::path $id {[Gmail]/Archiv/2026}] cur/1700000008*]] 1
# From the inbox it still goes into the year folder
set file [put_mail $id INBOX 6]
convops::run archive $id INBOX [list [list $file]] 1 0 0
expect "Archivieren aus dem Posteingang" \
    [llength [glob -nocomplain -directory [folders::path $id {[Gmail]/Archiv/2026}] cur/1700000006*]] 1

# An archive with a wildcard in its name does not swallow other folders
accounts::put $id folder_archive Stern*
foldertree::fill
expect "Archiv Stern*: Sternwarte/Kiel zählt weiter" [$tv set f:$id:Sternwarte/Kiel count] 1
expect "Archiv Stern*: Symbol von Sternwarte/Kiel" [$tv item f:$id:Sternwarte/Kiel -image] img::folder

file delete -force $home
puts [expr {$failed == 0 ? "Alles in Ordnung." : "$failed Fehler."}]
exit [expr {$failed > 0}]
