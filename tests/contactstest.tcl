#!/usr/bin/env tclsh
# KielMail - test of lib/contacts.tcl (collected addresses).
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org. Sends nothing and does not talk to a server.
# Usage: tclsh tests/contactstest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings, mails and the address file go there
set home [file join [pwd] contactstest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime folders threads mailops reply send folderops contacts} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run
toolconf::write_all

set version test                         ;# kielmail.tcl sets it, settings::save writes it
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
# A dict as compose::fields delivers it, as far as needed here
proc fields {to {cc ""} {bcc ""}} {
    return [dict create to $to cc $cc bcc $bcc]
}

# --- Remembering when sending ---
contacts::remember [fields "Anna Schmidt <anna@example.org>" "bernd@example.org" "geheim@example.org"]
expect "An und Kopie, ohne Blindkopie" [contacts::all] {{Anna Schmidt <anna@example.org>} bernd@example.org}

contacts::remember [fields "clara@example.org"]
expect "zuletzt verwendet zuerst" [lindex [contacts::all] 0] clara@example.org

contacts::remember [fields "ANNA@example.org"]
expect "keine Doppelten, Name bleibt erhalten" [lindex [contacts::all] 0] {Anna Schmidt <anna@example.org>}
expect "Anzahl danach" [llength [contacts::all]] 3

contacts::remember [fields {"Müller, Eva" <eva@example.org>, dora@example.org}]
expect "Name mit Komma bleibt ein Eintrag" [lindex [contacts::all] 0] {"Müller, Eva" <eva@example.org>}
expect "zweite Adresse dahinter" [lindex [contacts::all] 1] dora@example.org

contacts::remember [fields "kein gueltiger Eintrag, undisclosed-recipients:;"]
expect "Ungültiges wird nicht gemerkt" [llength [contacts::all]] 5

contacts::remember [fields "=?UTF-8?Q?J=C3=BCrgen?= <juergen@example.org>"]
expect "kodierter Name" [lindex [contacts::all] 0] {Jürgen <juergen@example.org>}

contacts::remember [fields "=?UTF-8?Q?x=40evil.example=2C?= <echt@example.org>"]
expect "kodiertes Komma schmuggelt keine Adresse ein" [lindex [contacts::all] 0] \
    {"x@evil.example," <echt@example.org>}
expect "kein Eintrag für die fremde Adresse" \
    [lsearch -glob [lmap e [contacts::all] {send::address_of $e}] *evil*] -1

contacts::remember [fields "=?UTF-8?Q?Name=0AZweite_Zeile?= <zeile@example.org>"]
set fd [open $contacts::file]
set lines [split [string trimright [read $fd] \n] \n]
close $fd
expect "ein Eintrag bleibt eine Zeile" [llength $lines] [llength [contacts::all]]
expect "Datei nur für den Nutzer lesbar" [file attributes $contacts::file -permissions] 00600

# --- Once from the sent folder ---
set id [accounts::create Privat]
accounts::put $id address ich@example.org
folderops::make_maildir [folders::path $id Sent]
proc sent {key time text} {
    set file [file join [folders::path $::id Sent] cur $key:2,S]
    set fd [open $file w]
    fconfigure $fd -translation binary
    puts -nonewline $fd [encoding convertto utf-8 $text]
    close $fd
    file mtime $file $time
}
file delete $contacts::file
contacts::remember [fields "zuletzt@example.org"]
sent alt 1000 "From: ich@example.org\nTo: alt@example.org, neu@example.org\nSubject: a\n\nx\n"
sent neu 2000 "From: ich@example.org\nTo: =?UTF-8?Q?J=C3=BCrgen?= <neu@example.org>,\n \"Muster, Anna\" <anna@example.org>\nCc: kopie@example.org\nSubject: b\n\nTo: imtext@example.org\n"
sent ohne 500 "From: ich@example.org\nTo: undisclosed-recipients:;\nSubject: c\n\nx\n"
contacts::collect_once $id
expect "Gesendet: Reihenfolge, Namen, ohne Text" [contacts::all] \
    {zuletzt@example.org {Jürgen <neu@example.org>} {"Muster, Anna" <anna@example.org>} kopie@example.org alt@example.org}
expect "als erledigt vermerkt" [accounts::get $id addresses_collected] 1

file delete $contacts::file
contacts::collect_once $id
expect "läuft nur einmal" [contacts::all] {}

set other [accounts::create Leer]
accounts::put $other address leer@example.org
folderops::make_maildir [folders::path $other INBOX]
contacts::collect_once $other
expect "ohne Gesendet-Ordner: später noch einmal" [accounts::get $other addresses_collected] 0

# --- Address book (only with khard installed) ---
if {[syscheck::have khard]} {
    set book [file join [accounts::contacts_dir $id] buch]
    file mkdir $book
    proc card {key name mails {extra ""}} {
        set text "BEGIN:VCARD\r\nVERSION:3.0\r\nUID:$key\r\nFN:$name\r\nN:$name;;;;\r\n"
        foreach mail $mails {
            append text "EMAIL:$mail\r\n"
        }
        append text $extra "END:VCARD\r\n"
        set fd [open [file join $::book $key.vcf] w]
        fconfigure $fd -translation binary
        puts -nonewline $fd [encoding convertto utf-8 $text]
        close $fd
    }
    card a "Anna Buch" {anna@example.org anna.zwei@example.org} "NOTE:Kassenwart\r\n"
    card b "Bernd Buch" bernd@example.org
    card c "Müller" mueller@example.org
    set fd [open [file join $book kaputt.vcf] w]
    puts -nonewline $fd "BEGIN:VCARD\r\nKAPUTT\r\n"
    close $fd
    toolconf::write_khard
    contacts::forget_book
    file delete $contacts::file $contacts::recent_file
    contacts::save [list "Anna Gesammelt <anna@example.org>" "anne@example.org"]

    expect "kaputte Karte versteckt die anderen nicht" [llength [contacts::book]] 4
    expect "Adressbuch vor Gesammelten, nichts doppelt" [contacts::search ann] \
        {{Anna Buch <anna@example.org>} {Anna Buch <anna.zwei@example.org>} anne@example.org}
    expect "Umlaut und Großschreibung" [contacts::search MÜLLER] {{Müller <mueller@example.org>}}
    expect "nur Name und Adresse, keine Notiz" [contacts::search Kassenwart] {}
    expect "Eingabe wird nie zum Befehl" [contacts::search "|exit"] {}

    contacts::remember [fields "Bernd Buch <bernd@example.org>" "neu@example.org"]
    expect "Adressbuch wird nicht mitgesammelt" [lmap e [contacts::all] {send::address_of $e}] \
        {neu@example.org anna@example.org anne@example.org}
    contacts::remember [fields "anna.zwei@example.org"]
    expect "Adressbuch: zuletzt verwendet zuerst" [lindex [contacts::search buch] 0] \
        {Anna Buch <anna.zwei@example.org>}
    expect "dahinter die vorher verwendete" [lindex [contacts::search buch] 1] \
        {Bernd Buch <bernd@example.org>}
}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
