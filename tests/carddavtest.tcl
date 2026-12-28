#!/usr/bin/env tclsh
# KielMail - test of lib/carddav.tcl: accounts that are removed while their
# contacts are synced, and the interval. Runs without a window. Uses a
# temporary home folder and a stand-in for vdirsyncer; talks to no server.
# Usage: tclsh tests/carddavtest.tcl

set root [file dirname [file dirname [file normalize [info script]]]]
set home [file join [pwd] carddavtest-home-[pid]]
file mkdir $home/bin
set env(HOME) $home
set env(PATH) "$home/bin:$env(PATH)"
# Stand-in: "sync" creates the folder of the address book, like the real one
set fd [open $home/bin/vdirsyncer w]
puts $fd "#!/bin/sh\ncat >/dev/null\necho \"\$3\" >>'$home/calls'\nsleep 0.3
case \$3 in sync) mkdir -p '$home/.local/share/kielmail/kontakte/'\$5/buch ;; esac"
close $fd
file attributes $home/bin/vdirsyncer -permissions 0755

# The modules this test needs, in the same order as in kielmail.tcl
foreach module {settings i18n syscheck keyring accounts toolconf mime folders threads message mailops reply send contacts carddav} {
    source -encoding utf-8 [file join $root lib $module.tcl]
}
i18n::init [file join $root msgs] de
syscheck::run
namespace eval mainwindow {
    variable status_kind ""
    proc status {args} {}
}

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
proc bgerror {text} { expect "kein Hintergrundfehler" $text "" }
# Wait until no sync is running
proc wait {} {
    while {$carddav::running ne ""} {
        vwait carddav::running
        update
    }
}
# What the dialog "Edit accounts" does when an account is removed
proc remove {id} {
    settings::remove_section "account $id"
    settings::save
    accounts::delete_data $id 0
}
proc sections {} { return [dict keys [settings::parse_file $settings::file]] }

foreach name {Privat Verein} {
    set id [accounts::create $name]
    accounts::put $id address $id@example.org
    accounts::put $id imap_user $id
    accounts::put $id carddav_url https://dav.example.org/$id/
}
settings::save

# --- A normal sync ---
carddav::add verein
wait
expect "Abgleich merkt sich die Adresse" [accounts::get verein carddav_synced_url] \
    https://dav.example.org/verein/

# --- Removed during the sync (KM4) ---
foreach {what step} {"beim Suchen der Adressbücher" discover "beim Abgleich" sync} {
    if {"privat" ni [accounts::ids]} {
        accounts::create Privat
        accounts::put privat address privat@example.org
        accounts::put privat imap_user privat
        accounts::put privat carddav_url https://dav.example.org/privat/
    }
    carddav::add privat
    while {$carddav::step ne $step} {
        vwait carddav::step
    }
    after 100 {remove privat}
    wait
    expect "Konto entfernt $what: bleibt weg" \
        [list [accounts::ids] [sections]] {verein {{account verein} general}}
    expect "  Kopie des Adressbuchs auch" [file exists [accounts::contacts_dir privat]] 0
}

# The first fetch collects the recipients of "Sent", but not any more
# when the account was removed in the meantime
file mkdir [folders::path weg Sent]/cur [folders::path weg Sent]/new
set fd [open [folders::path weg Sent]/cur/a:2,S w]
puts $fd "From: ich@example.org\nTo: Eva <eva@example.org>\nSubject: x\n\nx"
close $fd
contacts::collect_once weg
expect "Erster Abruf eines entfernten Kontos: kein Geisterkonto" [accounts::ids] verein

file delete -force $home
puts [expr {$failed ? "$failed Fehler" : "Alle Tests bestanden"}]
exit [expr {$failed ? 1 : 0}]
