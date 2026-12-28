#!/usr/bin/env tclsh
# KielMail - test of actions on search results, in the whole program: they
# must only touch the copy of a mail that is shown (DESIGN.md, section 20).
# Needs a display (e.g. Xvfb) and notmuch. Uses a temporary home folder and
# stand-ins for the tools that would talk to a server or the keyring.
# Usage: tclsh tests/searchactiontest.tcl

set test_root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] searchactiontest-home-[pid]]
file mkdir $home/bin $home/.config/kielmail
set env(HOME) $home
# A folder of its own for the named pipe: otherwise this KielMail would find
# another one that is running, hand over to it and end (lib/mailto.tcl)
set env(XDG_RUNTIME_DIR) $home
set env(PATH) "$home/bin:$env(PATH)"
foreach tool {mbsync msmtp secret-tool curl vdirsyncer} {
    set fd [open $home/bin/$tool w]
    puts $fd "#!/bin/sh\nexit 0"
    close $fd
    file attributes $home/bin/$tool -permissions 0755
}

set test_failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what:\n  bekommen: \"$result\"\n  erwartet: \"$expected\""
        incr ::test_failed
    }
}
proc bgerror {text} { expect "kein Hintergrundfehler" $text "" }
proc pause {ms} {
    after $ms {set ::go 1}
    vwait ::go
}

# One account with its folders
set fd [open $home/.config/kielmail/kielmail.conf w]
puts $fd "\[general\]\nlanguage = de\nreported_missing = tktray khard w3m gpg\n"
puts $fd "\[account privat\]\nname = Privat\naddress = ich@example.org\nfetch_minutes = 0"
puts $fd "imap_server = imap.example.org\nimap_user = ich\nsmtp_server = smtp.example.org\nsmtp_user = ich"
close $fd
set top $home/.local/share/kielmail/mail/privat
foreach folder {INBOX Sent Archives Trash Junk} {
    foreach sub {cur new tmp} {
        file mkdir $top/$folder/$sub
    }
}
# Write one mail. key: Message-ID; name: start of the file name
proc mail {folder key name subject body {minute 0}} {
    set fd [open $::top/$folder/cur/$name:2,S w]
    puts $fd "From: ich@example.org\nTo: ich@example.org\nSubject: $subject"
    puts $fd "Date: Mon, 2 Nov 2026 10:[format %02d $minute]:00 +0100\nMessage-ID: <$key@example.org>\n\n$body"
    close $fd
}
# The mails of a folder, without flags
proc names {folder} {
    return [lsort [lmap f [glob -nocomplain $::top/$folder/{cur,new}/*] {
        lindex [split [file tail $f] :,] 0
    }]]
}
proc subjects {} { return [lmap c $convlist::conversations {dict get $c subject}] }

# A mail to oneself: the same Message-ID in the inbox and in "Sent"
mail INBOX selbst selbst-in  "An mich" Regatta 30
mail Sent  selbst selbst-out "An mich" Regatta 30
mail INBOX andere andere     "Andere"  Regatta 10
# One copy in the inbox, one was deleted
mail INBOX doppelt doppelt-in  "Doppelt" Leuchtturm
mail Trash doppelt doppelt-weg "Doppelt" Leuchtturm
# In the inbox and in a folder with all mails, as on some servers
mail INBOX    alles alles-in  "Alles" Hafenfest
mail Archives alles alles-arc "Alles" Hafenfest
# With the number that mbsync puts into the name
mail INBOX nummer1 "nummer1,U=7" "Nummer eins" Kompass 20
mail INBOX nummer2 "nummer2,U=8" "Nummer zwei" Kompass 10

set argv {}
source $test_root/kielmail.tcl
pause 1500

# --- A mail to oneself ---
convlist::start_search privat Regatta
expect "beide Unterhaltungen gefunden" [subjects] {{An mich} Andere}
convlist::select 0
convops::delete
expect "Löschen trifft die Kopie im Posteingang" [names INBOX] \
    {alles-in andere doppelt-in nummer1 nummer2}
expect "  Kopie in Gesendet bleibt" [names Sent] selbst-out
expect "  danach ist die nächste Unterhaltung gewählt" \
    [dict get [lindex $convlist::conversations $convlist::selected] subject] Andere
expect "  die Mail bleibt über Gesendet auffindbar" [subjects] {{An mich} Andere}

# --- One copy in the trash does not hide the other ---
convlist::start_search privat Leuchtturm
expect "Kopie im Papierkorb versteckt die andere nicht" [subjects] Doppelt
expect "  gezeigt wird die im Posteingang" \
    [lmap f [dict get [lindex $convlist::conversations 0] files] {file tail $f}] doppelt-in:2,S

# --- Inbox and archive ---
convlist::start_search privat Hafenfest
convlist::select 0
convops::delete
expect "Posteingang vor Archiv" [list [names Archives] [lsearch [names INBOX] alles*]] {alles-arc -1}

# --- One mail from its card ---
mail INBOX karte karte-in  "Karte" Segel 30
mail Sent  karte karte-out "Karte" Segel 30
mail INBOX karte2 karte2   "Danach" Segel 10
convlist::start_search privat Segel
convlist::select 0
convops::mail delete [lindex [dict get [lindex $convlist::conversations 0] files] 0]
expect "Eine Mail von der Karte: Posteingang" [lsearch [names INBOX] karte-in] -1
expect "  Gesendet bleibt" [expr {"karte-out" in [names Sent]}] 1
expect "  nächste gewählt" \
    [dict get [lindex $convlist::conversations $convlist::selected] subject] Danach

# --- Archiving changes the name of the file; the next one is selected ---
convlist::start_search privat Kompass
convlist::select 0
convops::archive
expect "Archiviert mit ,U=: nächste gewählt" \
    [dict get [lindex $convlist::conversations $convlist::selected] subject] "Nummer zwei"

# --- The same from a card: the mail was all there was of its conversation ---
proc selected {} {
    if {$convlist::selected < 0} { return "" }
    return [dict get [lindex $convlist::conversations $convlist::selected] subject]
}
mail INBOX blatt1 blatt1 "Blatt eins" Kladde 30
mail INBOX blatt2 blatt2 "Blatt zwei" Kladde 20
convlist::start_search privat Kladde
convlist::select 0
convops::mail archive [lindex [dict get [lindex $convlist::conversations 0] files] 0]
expect "Von der Karte archiviert: nächste gewählt" [selected] "Blatt zwei"

# --- A fetch gives a mail its number: it stays selected ---
convlist::select [lsearch -exact [subjects] "Blatt zwei"]
file rename $top/INBOX/cur/blatt2:2,S $top/INBOX/cur/blatt2,U=20:2,S
convlist::show privat $convlist::folder
expect "Nach dem Abruf bleibt die Auswahl" [selected] "Blatt zwei"
expect "  alter Name wird gefunden" \
    [lmap f [convops::current_files [list $top/INBOX/cur/blatt2:2,S]] {file tail $f}] blatt2,U=20:2,S
# Names that only begin in the same way belong to other mails
mail INBOX blatt22 blatt22 "Anderes Blatt" Kladde
file rename $top/INBOX/cur/blatt2,U=20:2,S $home/weg
expect "  aber keine andere Mail" [convops::current_files [list $top/INBOX/cur/blatt2:2,S]] ""

# --- Searched during a fetch: afterwards the new mails are there too (SM3) ---
set fetch::running privat
mail INBOX leine1 leine1 "Leine" Vorspring
convlist::start_search privat Vorspring
expect "Während des Abrufs noch nicht im Index" [subjects] {}
set fetch::running ""
search::update_index
while {$search::running} { vwait search::running }
pause 300
expect "  danach erscheint sie von selbst" [subjects] Leine
expect "  ohne ausgewählt zu werden" [selected] ""

# --- An action waits for a fetch, meanwhile the user goes on (SM2) ---
rename fetch::busy fetch::busy_real
proc fetch::busy {id} { return $::busy }
set busy 0
# Start an action during a fetch, do something else, let the fetch end
proc meanwhile {action script} {
    set ::busy 1
    {*}$action
    uplevel #0 $script
    set ::busy 0
    pause 700
}
foreach n {1 2 3 4 5 6} {
    mail INBOX warten$n warten$n "Warten $n" Schleuse [expr {60 - 10 * $n}]
}
foreach n {1 2 3} {
    # Unread mails in another folder
    mail Archives ziel$n ziel$n "Ziel $n" Ankerplatz $n
    file rename $top/Archives/cur/ziel$n:2,S $top/Archives/cur/ziel$n:2,
}
convlist::end_search
.left.tv selection set f:privat:INBOX
pause 100
convlist::select [lsearch -exact [subjects] "Warten 1"]
meanwhile convops::delete {.left.tv selection set f:privat:Archives; update}
expect "Anderer Ordner: Mail gelöscht" [lsearch [names INBOX] warten1] -1
expect "  der andere Ordner bleibt" $convlist::folder Archives
expect "  dort nichts gewählt" [selected] ""
expect "  und nichts gelesen" [llength [glob $top/Archives/cur/ziel*:2,]] 3
.left.tv selection set f:privat:INBOX
pause 100
convlist::select [lsearch -exact [subjects] "Warten 2"]
meanwhile convops::delete {convlist::select [lsearch -exact [subjects] "Warten 5"]}
expect "Andere Mail gewählt: sie bleibt es" [selected] "Warten 5"
expect "  gelöscht ist die richtige" [lsearch [names INBOX] warten2] -1
convlist::select [lsearch -exact [subjects] "Warten 3"]
meanwhile convops::delete {convlist::start_search privat Ankerplatz}
expect "Suche begonnen: nichts gewählt" [selected] ""
expect "  und nichts gelesen" [llength [glob $top/Archives/cur/ziel*:2,]] 3
convlist::end_search
pause 100
set place [lsearch -exact [subjects] "Warten 4"]
set below [lindex [subjects] $place+1]
convlist::select $place
meanwhile convops::delete {}
expect "Nichts anderes getan: nächste gewählt" [selected] $below

# --- Many hits: only the newest 1000, with the total number (SM4) ---
for {set i 0} {$i < 1010} {incr i} {
    set fd [open $top/INBOX/cur/viele$i:2,S w]
    puts $fd "From: a@example.org\nTo: ich@example.org\nSubject: Nummer $i\nMessage-ID: <viele$i@example.org>"
    puts $fd "Date: [clock format [expr {1700000000 + 3600 * $i}] -format "%a, %d %b %Y %H:%M:%S +0000" -gmt 1]\n\nHeuhaufen"
    close $fd
}
mail Junk spam1 spam1 "Spam" Heuhaufen
convlist::start_search privat Heuhaufen
expect "Viele Treffer: die neuesten 1000" \
    [list [llength [subjects]] [lindex [subjects] 0] [lindex [subjects] end]] \
    {1000 {Nummer 1009} {Nummer 10}}
expect "  Hinweis mit der Gesamtzahl, ohne Spam" \
    [string match "*1000*1010*" [.mid.bar.l cget -text]] 1

if {[info exists env(SHOT)]} {
    update
    exec scrot -o $env(SHOT)
}

# After an action the results are loaded once, not a second time because
# the left column was drawn anew
pause 300
set loads 0
trace add execution search::find enter {apply {args { incr ::loads }}}
convlist::select 0
convops::toggle_star
pause 300
expect "Stern lädt die Treffer einmal" $loads 1
expect "  und ist zu sehen" [dict get [lindex $convlist::conversations 0] flagged] 1
# After a fetch they are loaded again, for new mails
foldertree::fill
pause 300
expect "nach einem Abruf neu geladen" $loads 2

convlist::start_search privat Kompass
expect "wenige Treffer: kein Hinweis" [.mid.bar.l cget -text] "Suche: Kompass"
# The end of the search shows the folder again
convlist::end_search
pause 100
expect "Suche beendet: wieder der Ordner" [expr {[llength $convlist::conversations] > 1005}] 1

# --- notmuch is installed while KielMail is running (SN2) ---
# Without /usr/bin in the PATH, notmuch is "not installed"
set path $env(PATH)
set env(PATH) $home/bin
array unset auto_execs
syscheck::dialog
destroy .syscheck
expect "ohne notmuch: Suchfeld gesperrt" [.tb.search instate disabled] 1
set env(PATH) $path
syscheck::dialog
destroy .syscheck
expect "notmuch installiert, Systemprüfung: Suchfeld frei" [.tb.search instate disabled] 0
expect "  Index wird aufgebaut" $search::running 1
while {$search::running} {
    vwait search::running
}
syscheck::dialog
destroy .syscheck
expect "nichts geändert: kein neuer Lauf" $search::running 0

file delete -force $home
puts [expr {$test_failed ? "$test_failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$test_failed ? 1 : 0}]
