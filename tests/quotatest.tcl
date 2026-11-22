#!/usr/bin/env tclsh
# KielMail - test of the storage display: answer of the server, limit,
# percent and colour. Runs without a window and without a network.
# Usage: tclsh tests/quotatest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]

# Temporary home folder, so the real settings are not touched
set home [file join [pwd] quotatest-home-[pid]]
file mkdir $home
set env(HOME) $home

source -encoding utf-8 [file join $root lib settings.tcl]
source -encoding utf-8 [file join $root lib i18n.tcl]
i18n::init [file join $root msgs] en
source -encoding utf-8 [file join $root lib accounts.tcl]
source -encoding utf-8 [file join $root lib quota.tcl]

set failed 0
# Compare a result with the expected value and print the outcome
proc expect {what result expected} {
    if {$result eq $expected} {
        puts "ok      $what"
    } else {
        puts "FEHLER  $what: '$result' statt '$expected'"
        incr ::failed
    }
}

# --- Answer of the server ---
expect "Antwort des Servers" \
    [quota::parse "* QUOTAROOT INBOX INBOX\r\n* QUOTA INBOX (STORAGE 50 1048576)\r\n"] {50 1048576}
expect "Mehrere Ressourcen" \
    [quota::parse "* QUOTA \"\" (MESSAGE 3 100 STORAGE 10 20)\r\n"] {10 20}
expect "Nur Anzahl der Mails" [quota::parse "* QUOTA INBOX (MESSAGE 3 100)\r\n"] ""
expect "Keine Quota" [quota::parse "* QUOTAROOT INBOX\r\n"] ""

# --- Colours at the limits ---
foreach {percent colour} {0 green 69 green 70 yellow 89 yellow 90 red 100 red} {
    expect "$percent % ist $colour" [quota::level $percent] $colour
}

# --- Limit from the server, or the one entered ---
set id [accounts::create "Test"]
expect "Ohne Daten" [quota::percent $id] ""
set quota::used($id) 699
set quota::server_limit($id) 1000
expect "Abgerundet" [quota::percent $id] 69
accounts::put $id quota_mb 1
expect "Eingetragenes Limit hat Vorrang" [quota::percent $id] 68
accounts::put $id quota_mb 08
expect "Ungültiges Limit: Wert vom Server" [quota::percent $id] 69
set quota::server_limit($id) 0
accounts::put $id quota_mb ""
expect "Limit 0: keine Anzeige" [quota::percent $id] ""

# --- Limit field ---
foreach {value ok} {"" 1 2048 1 0 0 08 0 -5 0 1.5 0 abc 0} {
    expect "Feld '$value'" [accounts::valid_quota $value] $ok
}

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed > 0}]
