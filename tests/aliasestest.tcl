#!/usr/bin/env tclsh
# KielMail - test of the other sender addresses (aliases, DESIGN.md
# sections 8 and 13): reading the field, choosing the sender of a reply
# or forward, the From line of the mail.
# Runs without a window. Uses a temporary home folder and only addresses
# at example.org, and sends nothing.
# Usage: tclsh tests/aliasestest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder: settings and mails go there
set home [file join [pwd] aliasestest-home-[pid]]
file mkdir $home
set env(HOME) $home

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n keyring accounts syscheck toolconf mime message outgoing send reply} {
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

# Two own accounts; "Privat" has two other addresses
foreach {name address} {Privat ich@example.org Verein verein@example.org} {
    set id [accounts::create $name]
    accounts::put $id address $address
    accounts::put $id sender_name "Ich Selbst"
}
syscheck::run                  ;# which tools are installed
set privat [lindex [accounts::ids] 0]
set verein [lindex [accounts::ids] 1]
accounts::put $privat aliases " info@example.org, Shop@Example.org ,,kaputt, ICH@example.org"

# --- Reading the field ---
expect "nur gültige, ohne Hauptadresse" [accounts::aliases $privat] {info@example.org Shop@Example.org}
expect "alle Adressen" [accounts::addresses $privat] {ich@example.org info@example.org Shop@Example.org}
expect "ohne Aliase" [accounts::aliases $verein] {}
expect "Prüfung meldet Ungültiges" [llength [accounts::check_aliases "a@example.org, kaputt, ,b@"]] 2
expect "Prüfung leeres Feld" [accounts::check_aliases ""] {}
expect "eigene Adresse: Alias" [accounts::is_own_address shop@example.org] 1
expect "eigene Adresse: Hauptadresse" [accounts::is_own_address VEREIN@example.org] 1
expect "fremde Adresse" [accounts::is_own_address anna@example.org] 0
expect "Alias zählt beim Antworten als eigen" [reply::is_own "Shop <SHOP@example.org>"] 1

# Write a test mail into the inbox of an account
set number 0
proc mail {id text} {
    incr ::number
    set folder [file join [accounts::maildir $id] INBOX cur]
    file mkdir $folder
    set path [file join $folder $::number.test:2,S]
    set fd [open $path w]
    fconfigure $fd -encoding utf-8 -translation lf
    puts -nonewline $fd $text
    close $fd
    return $path
}
set rest "Subject: Test\nDate: Fri, 20 Nov 2026 09:30:00 +0100\n\nHallo\n"

# --- Choosing the sender ---
set m [mail $privat "From: anna@example.org\nTo: bob@example.org, Shop <SHOP@example.org>\nCc: info@example.org\n$rest"]
expect "Alias in To, Schreibweise aus dem Konto" [reply::sender $m $privat] Shop@Example.org
set m [mail $privat "From: anna@example.org\nTo: info@example.org\nCc: shop@example.org\n$rest"]
expect "To vor Cc" [reply::sender $m $privat] info@example.org
set m [mail $privat "From: anna@example.org\nTo: bob@example.org\nCc: Info <INFO@example.org>\n$rest"]
expect "Alias in Cc" [reply::sender $m $privat] info@example.org
set m [mail $privat "From: anna@example.org\nTo: liste@example.org\nDelivered-To: shop@example.org\n$rest"]
expect "Delivered-To" [reply::sender $m $privat] Shop@Example.org
set m [mail $privat "From: anna@example.org\nTo: info@example.org\nDelivered-To: shop@example.org\n$rest"]
expect "To vor Delivered-To" [reply::sender $m $privat] info@example.org
set m [mail $privat "From: anna@example.org\nTo: liste@example.org\nDelivered-To: fremd@example.org\n$rest"]
expect "nichts gefunden: Hauptadresse" [reply::sender $m $privat] ""
set m [mail $privat "From: anna@example.org\nTo: ich@example.org, info@example.org\n$rest"]
expect "Hauptadresse zuerst in To" [reply::sender $m $privat] ich@example.org
set m [mail $verein "From: anna@example.org\nTo: info@example.org\n$rest"]
expect "Alias eines anderen Kontos zählt nicht" [reply::sender $m $verein] ""
set m [mail $privat "From: anna@example.org\nTo: \"info@example.org\" <evil@example.org>\n$rest"]
expect "Adresse im Namen zählt nicht" [reply::sender $m $privat] ""

# --- Reply all: no own alias in Cc ---
set m [mail $privat "From: anna@example.org\nTo: info@example.org, bob@example.org\nCc: shop@example.org\n$rest"]
expect "Allen antworten ohne Aliase" [reply::recipients $m 1] [dict create to anna@example.org cc bob@example.org]
expect "Antwortfelder mit Absender" [dict get [reply::fields $m 0] from] info@example.org

# --- From line of the mail ---
set ::version test              ;# kielmail.tcl sets it, the User-Agent line needs it
proc from_line {fields} {
    regexp -line {^From: (.*)$} [outgoing::build $fields] -> line
    return $line
}
set base [dict create id $privat to anna@example.org cc "" bcc "" subject Test body "Hallo\n" attachments {}]
expect "ohne from: Hauptadresse" [from_line $base] {"Ich Selbst" <ich@example.org>}
expect "Alias" [from_line [dict merge $base {from SHOP@example.org}]] {"Ich Selbst" <Shop@Example.org>}
expect "fremde Adresse wird nicht übernommen" [from_line [dict merge $base {from evil@example.org}]] {"Ich Selbst" <ich@example.org>}
expect "Alias eines anderen Kontos" [from_line [dict merge $base [list id $verein from info@example.org]]] {"Ich Selbst" <verein@example.org>}

file delete -force $home
if {$failed > 0} {
    puts "$failed Tests fehlgeschlagen."
    exit 1
}
puts "Alle Tests bestanden."
# A module may have loaded Tk: without exit its event loop would go on
exit 0
