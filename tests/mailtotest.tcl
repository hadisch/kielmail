#!/usr/bin/env tclsh
# KielMail - test of lib/mailto.tcl (links from outside, named pipe).
# Runs without a window, uses a temporary home folder and sends nothing.
# Usage: tclsh tests/mailtotest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary folders: the real pipe of a running KielMail is not touched
set home [file join [pwd] mailtotest-home-[pid]]
file mkdir $home
set env(HOME) $home
set env(XDG_RUNTIME_DIR) $home

set env(XDG_DATA_HOME) [file join $home user]
set env(XDG_DATA_DIRS) [file join $home system]

foreach module {settings i18n mailto} {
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

# What counts as a link
expect "normaler Link" [mailto::is_link mailto:a@example.org] 1
expect "Großschreibung" [mailto::is_link MAILTO:a@example.org] 1
expect "Webadresse" [mailto::is_link https://example.org] 0
expect "Zeilenumbruch" [mailto::is_link "mailto:a@example.org\nmailto:b@example.org"] 0
expect "zu lang" [mailto::is_link mailto:[string repeat a 2000]] 0
expect "Argumente" [mailto::link_from_args {--x datei.txt mailto:a@example.org}] mailto:a@example.org
expect "keine Links" [mailto::link_from_args {--x datei.txt}] ""

# Write a menu entry below the given data folder
proc write_entry {data lines} {
    file mkdir [file join $data applications]
    set fd [open [file join $data applications kielmail.desktop] w]
    puts $fd "\[Desktop Entry\]\n[join $lines \n]"
    close $fd
}

# The menu entry: also found in a system folder such as /usr/local/share
expect "kein Eintrag" [mailto::entry_file] ""
expect "kein Eintrag, Meldung" [string match "*install-desktop.sh*" [mailto::entry_problem]] 1
set good {{Exec=/opt/kielmail/kielmail.tcl %u} {MimeType=x-scheme-handler/mailto;}}
write_entry $env(XDG_DATA_DIRS) $good
expect "im Systemordner" [mailto::entry_file] [file join $env(XDG_DATA_DIRS) applications kielmail.desktop]
expect "Systemeintrag in Ordnung" [mailto::entry_problem] ""
write_entry $env(XDG_DATA_DIRS) {{Exec=/opt/kielmail/kielmail.tcl %u}}
expect "ohne MimeType" [string match "*MimeType=*" [mailto::entry_problem]] 1
write_entry $env(XDG_DATA_DIRS) {{Exec=/opt/kielmail/kielmail.tcl} {MimeType=x-scheme-handler/mailto;}}
expect "ohne %u" [string match "*veraltet*" [mailto::entry_problem]] 1
write_entry $env(XDG_DATA_DIRS) {{Exec="/opt/kielmail/kielmail.tcl" %u} {MimeType=x-scheme-handler/mailto;}}
expect "unnötige Anführungszeichen" [string match "*veraltet*" [mailto::entry_problem]] 1
write_entry $env(XDG_DATA_DIRS) {{Exec="/opt/kiel mail/kielmail.tcl" %u} {MimeType=x-scheme-handler/mailto;}}
expect "nötige Anführungszeichen" [mailto::entry_problem] ""
write_entry $env(XDG_DATA_HOME) $good
expect "Benutzerordner hat Vorrang" [mailto::entry_file] [file join $env(XDG_DATA_HOME) applications kielmail.desktop]

# Nobody is listening: the program must start normally and not hang
expect "ohne Pipe" [mailto::hand_over mailto:a@example.org] 0
exec mkfifo -m 600 [mailto::pipe_path]
expect "alte Pipe ohne Leser" [mailto::hand_over mailto:a@example.org] 0
expect "Ordner privat" [file attributes [file dirname [mailto::pipe_path]] -permissions] 040700

# A running program receives the link; open_link is replaced by a recorder
proc mailto::open_link {link} { set ::received $link }
mailto::listen
set link "mailto:a@example.org?subject=Gr%C3%BC%C3%9Fe"
expect "Übergabe" [mailto::hand_over $link] 1
after 2000 {set ::received timeout}
vwait ::received
expect "Link angekommen" $received $link

# A line that is not a link is ignored
unset received
set pipe [mailto::connect]
puts $pipe "https://example.org"
puts $pipe "mailto:b@example.org"
close $pipe
after 2000 {set ::received timeout}
vwait ::received
expect "nur der mailto-Link" $received mailto:b@example.org

# A second program must not start reading from the same pipe
set first $mailto::channel
mailto::listen
expect "nur ein Leser" $mailto::channel $first

close $mailto::channel
file delete -force $home
if {$failed > 0} {
    puts "$failed Tests fehlgeschlagen."
    exit 1
}
puts "Alle Tests bestanden."
