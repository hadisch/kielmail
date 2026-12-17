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

foreach module {settings i18n mailto links send} {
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
expect "nicht zu lang" [mailto::is_link mailto:[string repeat a 3990]] 1
expect "zu lang" [mailto::is_link mailto:[string repeat a 4000]] 0
expect "zu lang in Bytes" [mailto::is_link mailto:[string repeat ä 2000]] 0
expect "Argumente" [mailto::link_from_args {--x datei.txt mailto:a@example.org}] mailto:a@example.org
expect "keine Links" [mailto::link_from_args {--x datei.txt}] ""

# --attach: full paths, encoded, added to the link (or to "mailto:")
expect "--attach mit Link" \
    [mailto::link_from_args {--attach /x/a.pdf "/x/b c.pdf" -m mailto:a@example.org?subject=x}] \
    "mailto:a@example.org?subject=x&attach=/x/a.pdf&attach=/x/b%20c.pdf"
expect "--attach ohne Link" [mailto::link_from_args {--attach /x/Grüße.txt}] \
    "mailto:?attach=/x/Gr%C3%BC%C3%9Fe.txt"
expect "--attach relativ" [mailto::link_from_args {--attach a.txt}] \
    "mailto:?attach=[mailto::encode [file join [pwd] a.txt]]"
expect "Option beendet --attach" [mailto::link_from_args {--attach /x/a.txt -m b.txt}] \
    "mailto:?attach=/x/a.txt"

# Parts of a link (RFC 6068)
set f [mailto::fields "mailto:a@example.org,b@example.org?cc=c%40example.org&cc=%22M%C3%BCller%2C%20Eva%22%20%3Ce%40example.org%3E&bcc=geheim@example.org&subject=Gr%C3%BC%C3%9Fe%0D%0Aneu&body=Zeile%201%0D%0AZeile%202&to=d@example.org&in-reply-to=%3Cx%40y%3E"]
expect "An mit Parameter to" [dict get $f to] "a@example.org, b@example.org, d@example.org"
expect "Kopie mehrfach, Komma im Namen" [dict get $f cc] {c@example.org, "Müller, Eva" <e@example.org>}
expect "Blindkopie" [dict get $f bcc] geheim@example.org
expect "Betreff einzeilig" [dict get $f subject] "Grüße neu"
expect "Text mit Umbruch" [dict get $f body] "Zeile 1\nZeile 2"
expect "Pluszeichen bleibt" [dict get [mailto::fields "mailto:x@example.org?SUBJECT=a+b"] subject] a+b
expect "nur Anhang" [mailto::fields "mailto:?attach=%2Fx%2Fa.txt&attach=file:///x/b.txt"] \
    [dict create to {} cc {} bcc {} subject {} body {} attach {/x/a.txt file:///x/b.txt}]

# Files from links: only ordinary, visible files
set folder [file join $home dateien]
file mkdir $folder [file join $home .ssh]
foreach name {ok.txt .versteckt.txt} {
    close [open [file join $folder $name] w]
}
close [open [file join $home .ssh id_test] w]
file link -symbolic [file join $folder link.txt] [file join $home .ssh id_test]
set real [exec realpath -e [file join $folder ok.txt]]
expect "normale Datei" [mailto::checked_file [file join $folder ok.txt]] $real
expect "file://" [mailto::checked_file file://[file join $folder ok.txt]] $real
expect "file://localhost" [mailto::checked_file file://localhost[file join $folder ok.txt]] $real
expect "versteckte Datei" [mailto::checked_file [file join $folder .versteckt.txt]] ""
expect "versteckter Ordner" [mailto::checked_file [file join $home .ssh id_test]] ""
expect "Link in versteckten Ordner" [mailto::checked_file [file join $folder link.txt]] ""
expect "relativer Pfad" [mailto::checked_file ok.txt] ""
expect "Ordner" [mailto::checked_file $folder] ""
expect "fehlt" [mailto::checked_file [file join $folder fehlt.txt]] ""
expect "/proc" [mailto::checked_file /proc/self/status] ""
expect "fremder Rechner" [mailto::checked_file file://server/etc/hostname] ""

# --- Opening a link: files are only attached after a question ---
namespace eval links { proc account {} { return test } }
namespace eval mainwindow { proc status {text args} { set ::status $text } }
namespace eval compose { proc open_window {id fields} { set ::opened $fields; return .w } }
proc raise {args} {}
rename mailto::ask_files ask_files_real
proc mailto::ask_files {files} { set ::asked $files; return $::reply }
# Open a link; returns: files in the question, files attached
proc open_files {reply link} {
    set ::reply $reply
    set ::asked "keine Frage"
    set ::opened ""
    set ::status ""
    mailto::open_link $link
    return [list $::asked [dict get $::opened attachments]]
}
set ok [file join $folder ok.txt]
set hidden [file join $home .ssh id_test]
expect "Anhang nach Ja" [open_files 1 "mailto:a@example.org?attach=$ok"] [list [list $real] [list $real]]
expect "kein Anhang nach Nein" [open_files 0 "mailto:a@example.org?subject=x&attach=$ok"] [list [list $real] {}]
expect "  Rest des Links bleibt" [list [dict get $opened to] [dict get $opened subject]] {a@example.org x}
expect "  Statuszeile" $status "Die Dateien aus dem Link wurden nicht angehängt."
expect "ohne Anhang keine Frage" [open_files 1 "mailto:a@example.org"] {{keine Frage} {}}
expect "nur gesperrte Datei: keine Frage" [open_files 1 "mailto:a@example.org?attach=$hidden"] {{keine Frage} {}}
expect "  Statuszeile" $status "Diese Dateien wurden nicht angehängt: id_test"
expect "gesperrte Datei steht nicht in der Frage" \
    [open_files 1 "mailto:a@example.org?attach=$hidden&attach=$ok"] [list [list $real] [list $real]]
expect "nach --attach ebenso" [open_files 0 [mailto::link_from_args [list --attach $ok]]] [list [list $real] {}]
# In the question a path takes one line and shows no hidden characters
expect "Pfad in der Frage" [mailto::shown_path "/x/a\nb\u202etxt.exe"] "/x/a?b?txt.exe"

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
