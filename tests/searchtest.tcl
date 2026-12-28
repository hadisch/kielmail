#!/usr/bin/env tclsh
# KielMail - test of the query in lib/search.tcl.
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/searchtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings, mails and index go there
set home [file join [pwd] searchtest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders message threads mailops reply send folderops convops fetch search} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run                  ;# which tools are installed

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

# Two accounts with the usual folders
foreach {name address} {Privat ich@example.org Verein verein@example.org} {
    set id [accounts::create $name]
    accounts::put $id address $address
    foreach folder {INBOX Sent Archives Junk Trash} {
        folderops::make_maildir [folders::path $id $folder]
    }
}
lassign [accounts::ids] privat verein
toolconf::write_all

# Write one mail. key: short name for the Message-ID and the file name.
proc mail {id folder key from subject body {parent ""}} {
    set text "From: $from\nTo: ich@example.org\nSubject: $subject\n"
    append text "Date: Mon, 2 Nov 2026 10:[format %02d [incr ::minute]]:00 +0100\n"
    append text "Message-ID: <$key@example.org>\n"
    if {$parent ne ""} {
        append text "In-Reply-To: <$parent@example.org>\nReferences: <$parent@example.org>\n"
    }
    append text "MIME-Version: 1.0\nContent-Type: text/plain; charset=UTF-8\n"
    append text "Content-Transfer-Encoding: quoted-printable\n\n$body\n"
    set fd [open [file join [folders::path $id $folder] cur $key:2,S] w]
    fconfigure $fd -encoding utf-8
    puts -nonewline $fd $text
    close $fd
}
set minute 0

# A conversation over three folders; only the first mail has the word
mail $privat INBOX    a1 "Anna <anna@example.org>" "Segeltermin" "Treffen zur Kielregatta"
mail $privat Sent     a2 "Ich <ich@example.org>"   "Re: Segeltermin" "Ich komme" a1
mail $privat Archives a3 "Bernd <bernd@example.org>" "Re: Segeltermin" "Ich auch" a2
# Encoded text, a mail only in sent, spam, trash, another account
mail $privat INBOX b1 "Clara <clara@example.org>" "Grillen" "Gr=C3=BC=C3=9Fe von M=C3=BCller"
mail $privat Sent  c1 "Ich <ich@example.org>" "Nur gesendet" "Einzelwort Sonnenschein"
mail $privat Junk  d1 "Spam <spam@example.org>" "Werbung" "Kielregatta billig"
mail $privat Trash e1 "Alt <alt@example.org>" "Weg" "Kielregatta alt"
mail $verein INBOX f1 "Dora <dora@example.org>" "Fremd" "Kielregatta im Verein"
# A subject that would be dangerous as code
mail $privat INBOX g1 "Eve <eve@example.org>" {[exit 7] $env(HOME)} "Klammerwort"
proc search::reload {} {}          ;# no window here
namespace eval mainwindow {
    variable status_kind ""
    proc status {args} {}
}
search::update_index
while {$search::running} {
    vwait search::running
}

# Subjects of the conversations found
proc subjects {conversations} {
    return [lmap c $conversations {dict get $c subject}]
}
proc names {files} {
    return [lsort [lmap f $files {lindex [split [file tail $f] :] 0}]]
}

set r [search::find $privat Kielregatta]
expect "nur eigenes Konto, ohne Spam und Papierkorb" [subjects $r] Segeltermin
set c [lindex $r 0]
expect "ganze Unterhaltung über drei Ordner" [names [dict get $c files]] {a1 a2 a3}
expect "Aktionen: alles außer Gesendet" [names [dict get $c here]] {a1 a3}
expect "Ordner des Treffers" [dict get $c found] INBOX

expect "kodierter Text mit Umlaut" [subjects [search::find $privat Müller]] Grillen
expect "Suche nach Absender" [subjects [search::find $privat from:clara]] Grillen
expect "Suche im Betreff" [subjects [search::find $privat subject:Grillen]] Grillen
expect "kein Treffer" [search::find $privat Gibtesnicht] {}
expect "leere Eingabe" [search::find $privat "   "] {}

set r [search::find $privat Sonnenschein]
expect "nur in Gesendet: Aktion wirkt dort" [names [dict get [lindex $r 0] here]] c1
expect "nur in Gesendet: Ordner" [dict get [lindex $r 0] found] Sent

expect "Ausbruch aus der Klammer bleibt im Konto" \
    [subjects [search::find $privat "x) or (Kielregatta"]] Segeltermin
expect "Betreff bleibt Text" [subjects [search::find $privat Klammerwort]] {{[exit 7] $env(HOME)}}

# A mail is renamed (as when its flags change): the hit must still be found
set old [file join [folders::path $privat INBOX] cur b1:2,S]
file rename $old [file join [folders::path $privat INBOX] cur b1:2,FS]
set r [search::find $privat Müller]
expect "umbenannte Mail wird gefunden" [names [dict get [lindex $r 0] files]] b1

# Hooks of the user's own notmuch must never run: they belong to another
# index, the window would wait for them, and a failing pre-new hook stops
# the update (DESIGN.md, section 20)
set hooks [file join $home .config notmuch default hooks]
file mkdir $hooks
foreach hook {pre-new post-new} {
    set fd [open [file join $hooks $hook] w]
    puts $fd "#!/bin/sh\necho $hook >>\"$home/hooks.log\"\nexit 1"
    close $fd
    file attributes [file join $hooks $hook] -permissions 0755
}
mail $privat INBOX h1 "Hans <hans@example.org>" "Neu eins" "Leuchtturm"
expect "Suche trotz Hook aktuell" [subjects [search::find $privat Leuchtturm]] {{Neu eins}}
expect "Suche führt keine Hooks aus" [file exists $home/hooks.log] 0
file delete $home/hooks.log
# The run in the background, after a fetch
search::update_index
while {$search::running} {
    vwait search::running
}
expect "Hintergrundlauf ohne Fehler" $search::last_error ""
expect "Hintergrundlauf führt keine Hooks aus" [file exists $home/hooks.log] 0

# --- While a fetch runs the index is not brought up to date: a mail that
# was renamed in the meantime must still be found under its fixed name ---
mail $privat INBOX "n1,U=12" "Nora <nora@example.org>" "Nummer im Namen" "Ankerkette"
mail $privat INBOX n2 "Nora <nora@example.org>" "Ohne Nummer" "Ankerkette"
mail $privat INBOX n22 "Nora <nora@example.org>" "Ähnlicher Name" "Ankerkette"
expect "Namen mit ,U=" [lsort [subjects [search::find $privat Ankerkette]]] \
    {{Nummer im Namen} {Ohne Nummer} {Ähnlicher Name}}
set fetch::running $privat
set dir [folders::path $privat INBOX]/cur
file rename $dir/n1,U=12:2,S $dir/n1,U=12:2,FS
file rename $dir/n2:2,S $dir/n2,U=13:2,FS
expect "während des Abrufs umbenannt: alle Treffer da" \
    [lsort [subjects [search::find $privat Ankerkette]]] \
    {{Nummer im Namen} {Ohne Nummer} {Ähnlicher Name}}
file delete $dir/n2,U=13:2,FS
expect "  gelöscht: weg, keine andere dafür" \
    [lsort [subjects [search::find $privat Ankerkette]]] \
    {{Nummer im Namen} {Ähnlicher Name}}
set fetch::running ""

# The same Message-ID twice: one conversation, the copy in the inbox counts
mail $privat Archives z1 "Zoe <zoe@example.org>" "Zweimal" "Doppelanker"
mail $privat INBOX    z1 "Zoe <zoe@example.org>" "Zweimal" "Doppelanker"
set r [search::find $privat Doppelanker]
expect "doppelte Message-ID: eine Unterhaltung" [subjects $r] Zweimal
expect "  Aktionen auf die im Posteingang" \
    [lmap f [dict get [lindex $r 0] here] {search::folder_name $privat $f}] INBOX

# --- Single quotes and brackets are only characters ---
mail $privat INBOX r1 "Rolf <rolf@example.org>" "Rohr" "Ein 5\" Rohr (lang) aus Stahl"
foreach text {{5" Rohr} {"5 Rohr} {Rohr)} {(Rohr} {Rohr) lang} {)Rohr(} {"5 Rohr" "Stahl}} {
    expect "Suche nach <$text>" [subjects [search::find $privat $text]] Rohr
}
foreach {text count} {{"Rohr lang"} 1 {"lang Rohr"} 0 {(Rohr or Gibtesnicht) and Stahl} 1
        {(Rohr or Gibtesnicht) and Kupfer} 0 {"(Rohr" Stahl} 1} {
    expect "Paare gelten weiter: <$text>" [llength [search::find $privat $text]] $count
}
expect "nur ein Zeichen" [search::find $privat {"}] {}

# --- A query notmuch cannot read: its reason is shown ---
foreach {text part} {date:gestern {*Suchtext*date specification 'gestern'*} {Rohr and} *Suchtext*Syntax*} {
    expect "ungültig: $text" [list [catch {search::find $privat $text} message] \
        [string match $part $message] [string match *Query* $message]] {1 1 0}
}

# --- The first run was cut short (KielMail was closed): not ready yet ---
set mark [file join [toolconf::notmuch_db] kielmail-complete]
expect "nach dem ersten Lauf vollständig" [file exists $mark] 1
file delete $mark
expect "abgebrochener erster Lauf: noch nicht fertig" \
    [list [catch {search::find $privat Rohr} message] $message] \
    {1 {Der Suchindex ist noch nicht fertig.}}
search::update_index
expect "  der nächste Lauf gilt als erster" $search::first 1
while {$search::running} {
    vwait search::running
}
expect "  danach geht die Suche" [subjects [search::find $privat Rohr]] Rohr

# --- notmuch does not come to an end: the search does not wait for it ---
set real [auto_execok notmuch]
file mkdir $home/bin
set fd [open $home/bin/notmuch w]
puts $fd "#!/bin/sh\n\[ \"\$1\" = new \] && exec sleep 20\nexec $real \"\$@\""
close $fd
file attributes $home/bin/notmuch -permissions 0755
set env(PATH) "$home/bin:$env(PATH)"
array unset auto_execs
set start [clock milliseconds]
expect "Index gesperrt: Suche geht trotzdem" [subjects [search::find $privat Rohr]] Rohr
expect "  nach wenigen Sekunden" [expr {[clock milliseconds] - $start < 8000}] 1
expect "  und im Hintergrund geht es weiter" $search::running 1
catch {exec pkill -P [pid] -x sleep}
while {$search::running} {
    vwait search::running
}
file delete $home/bin/notmuch
array unset auto_execs

# --- A damaged index can be built anew ---
foreach file [glob [toolconf::notmuch_db]/xapian/*.glass] {
    set fd [open $file r+]
    fconfigure $fd -translation binary
    puts -nonewline $fd [string repeat \xa5 8192]
    close $fd
}
expect "beschädigter Index: Suche scheitert" [catch {search::find $privat Rohr}] 1
search::update_index
while {$search::running} {
    vwait search::running
}
expect "  der Lauf im Hintergrund auch" [expr {$search::last_error ne ""}] 1
proc tk_messageBox {args} {
    lappend ::questions [dict get $args -type]
    return yes
}
set questions {}
search::show_error
expect "  Angebot, ihn neu aufzubauen" $questions yesno
while {$search::running} {
    vwait search::running
}
expect "  danach geht die Suche wieder" [subjects [search::find $privat Rohr]] Rohr
expect "  gesperrt ist nicht beschädigt" [search::is_damaged \
    "A Xapian exception occurred opening database: Unable to get write lock on x: already locked"] 0

# Without an index the search says so instead of waiting
file delete -force [toolconf::notmuch_db]
expect "ohne Index eine Meldung" [catch {search::find $privat Kielregatta} message] 1
expect "Text der Meldung" $message "Der Suchindex ist noch nicht fertig."

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
